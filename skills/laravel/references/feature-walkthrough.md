# Laravel feature walkthrough: placing an order (API)

This is a complete, production-shaped example. Adapt the names and layout to the project's existing conventions. Do not paste it in blindly.

**Requirements:** an authenticated user places an order for 1–50 active products. Stock is reserved atomically, and the total is calculated server-side from current prices. A confirmation email is sent asynchronously. Users can only see their own orders.

## 1. Tests first (Pest)

```php
<?php
// tests/Feature/Orders/PlaceOrderTest.php

use App\Events\OrderPlaced;
use App\Models\Order;
use App\Models\Product;
use App\Models\User;
use Illuminate\Support\Facades\Event;

use function Pest\Laravel\actingAs;
use function Pest\Laravel\postJson;

beforeEach(fn () => Event::fake([OrderPlaced::class]));

it('places an order, totals it server-side and reserves stock', function () {
    $user = User::factory()->create();
    $product = Product::factory()->create(['price' => 1500, 'stock' => 10]);

    actingAs($user)
        ->postJson('/api/orders', ['items' => [['product_id' => $product->id, 'quantity' => 2]]])
        ->assertCreated()
        ->assertJsonPath('data.total', 3000)
        ->assertJsonPath('data.items.0.quantity', 2);

    expect($product->fresh()->stock)->toBe(8)
        ->and(Order::where('user_id', $user->id)->count())->toBe(1);

    Event::assertDispatched(OrderPlaced::class);
});

it('rejects quantities above available stock without side effects', function () {
    $product = Product::factory()->create(['stock' => 1]);

    actingAs(User::factory()->create())
        ->postJson('/api/orders', ['items' => [['product_id' => $product->id, 'quantity' => 5]]])
        ->assertUnprocessable()
        ->assertJsonValidationErrors('items');

    expect($product->fresh()->stock)->toBe(1)->and(Order::count())->toBe(0);
});

it('validates the payload', function (array $payload, string $errorKey) {
    actingAs(User::factory()->create())
        ->postJson('/api/orders', $payload)
        ->assertUnprocessable()
        ->assertJsonValidationErrors($errorKey);
})->with([
    'missing items' => [[], 'items'],
    'zero quantity' => [['items' => [['product_id' => 1, 'quantity' => 0]]], 'items.0.quantity'],
    'unknown product' => [['items' => [['product_id' => 999999, 'quantity' => 1]]], 'items.0.product_id'],
]);

it('requires authentication', function () {
    postJson('/api/orders', [])->assertUnauthorized();
});

it('prevents viewing another user\'s order', function () {
    $order = Order::factory()->create();

    actingAs(User::factory()->create())
        ->getJson("/api/orders/{$order->id}")
        ->assertForbidden();
});
```

Run the tests and watch them fail (`php artisan test --filter=PlaceOrder`) before implementing.

## 2. Migration

```php
// database/migrations/xxxx_create_orders_tables.php
public function up(): void
{
    Schema::create('orders', function (Blueprint $table) {
        $table->id();
        $table->foreignId('user_id')->constrained()->restrictOnDelete();
        $table->string('status', 20)->default('pending');
        $table->unsignedBigInteger('total');               // minor units (cents)
        $table->timestamps();

        $table->index(['user_id', 'created_at']);          // "my orders, newest first"
    });

    Schema::create('order_items', function (Blueprint $table) {
        $table->id();
        $table->foreignId('order_id')->constrained()->cascadeOnDelete();
        $table->foreignId('product_id')->constrained()->restrictOnDelete();
        $table->unsignedInteger('quantity');
        $table->unsignedBigInteger('unit_price');          // price snapshot at purchase time
        $table->timestamps();
    });
}

public function down(): void
{
    Schema::dropIfExists('order_items');
    Schema::dropIfExists('orders');
}
```

## 3. Enum and models

```php
// app/Enums/OrderStatus.php
enum OrderStatus: string
{
    case Pending = 'pending';
    case Paid = 'paid';
    case Cancelled = 'cancelled';

    public function isCancellable(): bool
    {
        return $this === self::Pending;
    }
}
```

```php
// app/Models/Order.php
class Order extends Model
{
    use HasFactory;

    protected $fillable = ['status', 'total'];

    protected function casts(): array
    {
        return ['status' => OrderStatus::class, 'total' => 'integer'];
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public function items(): HasMany
    {
        return $this->hasMany(OrderItem::class);
    }
}
```

`user_id` is deliberately **not** fillable. Orders are created through `$user->orders()->create(...)`, so ownership can never come from request input.

## 4. Policy

```php
// app/Policies/OrderPolicy.php
final class OrderPolicy
{
    public function viewAny(User $user): bool
    {
        return true;
    }

    public function view(User $user, Order $order): bool
    {
        return $order->user_id === $user->id;
    }

    public function create(User $user): bool
    {
        return $user->hasVerifiedEmail();
    }
}
```

## 5. Form Request

```php
// app/Http/Requests/StoreOrderRequest.php
final class StoreOrderRequest extends FormRequest
{
    public function authorize(): bool
    {
        return $this->user()->can('create', Order::class);
    }

    /** @return array<string, mixed> */
    public function rules(): array
    {
        return [
            'items' => ['required', 'array', 'min:1', 'max:50'],
            'items.*.product_id' => [
                'required', 'integer', 'distinct',
                Rule::exists('products', 'id')->where('is_active', true),
            ],
            'items.*.quantity' => ['required', 'integer', 'min:1', 'max:100'],
        ];
    }
}
```

## 6. Action (business logic)

```php
// app/Actions/Orders/PlaceOrder.php
final class PlaceOrder
{
    /**
     * @param  list<array{product_id:int, quantity:int}>  $items
     */
    public function handle(User $user, array $items): Order
    {
        $order = DB::transaction(function () use ($user, $items): Order {
            // Lock product rows so concurrent orders cannot oversell.
            $products = Product::query()
                ->whereIn('id', array_column($items, 'product_id'))
                ->lockForUpdate()
                ->get()
                ->keyBy('id');

            $lines = [];
            $total = 0;

            foreach ($items as $index => $item) {
                $product = $products->get($item['product_id']);

                if ($product === null || $product->stock < $item['quantity']) {
                    throw ValidationException::withMessages([
                        'items' => "Item #{$index} is no longer available in the requested quantity.",
                    ]);
                }

                $product->decrement('stock', $item['quantity']);

                $lines[] = [
                    'product_id' => $product->id,
                    'quantity' => $item['quantity'],
                    'unit_price' => $product->price,
                ];
                $total += $product->price * $item['quantity'];
            }

            $order = $user->orders()->create(['status' => OrderStatus::Pending, 'total' => $total]);
            $order->items()->createMany($lines);

            return $order;
        }, attempts: 3); // retry on deadlock

        OrderPlaced::dispatch($order); // after commit: listeners see persisted data

        return $order->load('items.product');
    }
}
```

## 7. Controller, resource and routes

```php
// app/Http/Controllers/Api/OrderController.php
final class OrderController extends Controller
{
    public function index(Request $request): AnonymousResourceCollection
    {
        $orders = $request->user()->orders()
            ->with('items.product:id,name')
            ->latest()
            ->cursorPaginate(20);

        return OrderResource::collection($orders);
    }

    public function store(StoreOrderRequest $request, PlaceOrder $placeOrder): JsonResponse
    {
        $order = $placeOrder->handle($request->user(), $request->validated('items'));

        return OrderResource::make($order)->response()->setStatusCode(201);
    }

    public function show(Order $order): OrderResource
    {
        Gate::authorize('view', $order);

        return OrderResource::make($order->load('items.product:id,name'));
    }
}
```

```php
// app/Http/Resources/OrderResource.php
final class OrderResource extends JsonResource
{
    public function toArray(Request $request): array
    {
        return [
            'id' => $this->id,
            'status' => $this->status->value,
            'total' => $this->total,
            'items' => OrderItemResource::collection($this->whenLoaded('items')),
            'created_at' => $this->created_at->toIso8601String(),
        ];
    }
}
```

```php
// routes/api.php  (Laravel 11+: create it with `php artisan install:api` if missing)
Route::middleware(['auth:sanctum', 'throttle:api'])->group(function () {
    Route::apiResource('orders', OrderController::class)->only(['index', 'store', 'show']);
});
```

## 8. Async side effect

```php
// app/Listeners/SendOrderConfirmation.php  (auto-discovered via the handle() type-hint)
final class SendOrderConfirmation implements ShouldQueue
{
    public int $tries = 3;

    public function backoff(): array
    {
        return [10, 60, 300];
    }

    public function handle(OrderPlaced $event): void
    {
        $event->order->user->notify(new OrderConfirmed($event->order));
    }
}
```

Add a listener test with `Notification::fake()` that calls `(new SendOrderConfirmation)->handle(new OrderPlaced($order))` and asserts `Notification::assertSentTo($user, OrderConfirmed::class)`.

## 9. Verify

```bash
php artisan test --filter=Order
php artisan test
vendor/bin/pint --dirty
vendor/bin/phpstan analyse   # if configured
```

## Why it is shaped this way

- **Security**: ownership comes from the authenticated user rather than from input. Prices come from the database, not the client. `Rule::exists` is scoped to active products. Policies cover reads.
- **Integrity**: the transaction and row locks prevent overselling. Deadlocks are retried. The event fires only after commit.
- **Performance**: there is one query for all products (no N+1), cursor pagination, an index serving the list query, and email sent off the request path.
- **Testability**: the action is callable from tests, jobs and commands, and the boundaries (events, notifications) are faked.
