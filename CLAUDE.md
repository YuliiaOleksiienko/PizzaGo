# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Commands

All commands run from the repository root (the folder containing PizzaGo.csproj). PizzaGo.sln sits one level up, outside the repository.

```bash
dotnet run                              # Run the app
dotnet build                            # Build only
dotnet ef database update               # Apply pending migrations
dotnet ef migrations add <Name>         # Add a new migration
dotnet ef migrations remove             # Remove last migration (before applying)
```

There are no tests in this project currently.

`appsettings.Development.json` is gitignored and holds the only connection string — without
it (or without `ASPNETCORE_ENVIRONMENT=Development`) every route returns 500. For running
the app as an agent (background start, Unix-socket connection to Postgres.app, curl smoke
tests), follow the `run-pizzago` skill in `.claude/skills/`.

## Conventions
- Prefer async/await for all EF Core operations (no synchronous calls).
- Controllers pass Response-DTOs to views, never EF entities directly.
- Register new services as `Scoped` in `Program.cs`.

## Workflow
- Run `dotnet build` after a series of changes to verify compilation.
- Do not edit already-applied migrations — create a new migration instead.

## ⚠️ Critical Coding Rules (Must Follow)

These encode bugs we already hit. Ignoring them reintroduces the same failures.

1. **HTMX redirects.** When an action is invoked via HTMX (`hx-post`) but needs a
   full-page client-side redirect (e.g. to the Success or Cart page), do NOT rely on
   `RedirectToAction` — HTMX swaps the response into the DOM instead of navigating.
   Check for the `HX-Request` header and set the `HX-Redirect` response header instead.

2. **Nullable safety (CS8604).** Nullable reference types are enabled. `_userManager
   .GetUserId(User)` returns `string?`. Always guard with `string.IsNullOrEmpty()` and
   handle it (e.g. `return Challenge();`) before passing the id into services such as
   `PlaceUserOrderAsync(userId)`. Passing it unchecked fails compilation.

3. **GET companion for protected checkout actions.** Identity redirects back via GET
   after login. Any `[Authorize]` checkout action a user may be redirected to must
   support `[HttpGet]` (or have a GET companion). Pure `[HttpPost]` endpoints return
   404 on the post-login redirect.

## Safety Rules (Must Follow)

This project was written by hand before Claude Code was used. Protect existing behavior.

- **Scope:** Change only what the task requires. Do not refactor, rename, reformat or
  "clean up" existing code unless asked. Conventions above apply to NEW code; if existing
  code violates them, mention it — don't fix it.
- **Plan first:** For any change touching more than one file, describe the plan and wait
  for approval before editing.
- **Database:** `dotnet ef database update`, `migrations remove`, `psql`, and any SQL that
  modifies data or schema require explicit user approval. Explain what will change first.
- **Secrets:** Never print, copy or modify `appsettings.Development.json` or
  `appsettings.json`. Never put connection strings or passwords in code, commits or output.
- **Legacy code:** Do not delete `Order` entity or other unused code without asking.

## Verification
1. `dotnet build` — must succeed with no new warnings.
2. Run the app via the `run-pizzago` skill and smoke-test affected routes with curl (expect 200).
3. Regenerate schema after migrations:
   `pg_dump -h /tmp -p 5435 --schema-only pizzago_db > docs/schema.sql`

## Known Issues (do not fix unless asked)
- User registration has errors (next task to investigate).
- Monetary columns use `numeric` without precision (should be `numeric(10,2)`).
- `Home` and `Order` controllers referenced in views don't exist yet.
- Not production-ready: Swagger enabled in all environments, relaxed password rules.

## Architecture

**PizzaGo** is an ASP.NET Core MVC (.NET 9) pizza ordering app backed by PostgreSQL.

### Request flow

Controllers are thin — they validate input and delegate to services. Services hold all
business logic and are registered as `Scoped` in `Program.cs`.

### Cart mechanism
The cart is stored entirely in the **ASP.NET session** (not the database) as a
JSON-serialized list. `CartService` reads/writes the session key `"PizzaCart"`. On
checkout, `CheckoutService` reads the session cart, persists it to `ConfirmedOrders` +
`OrderDetails`, then clears the session.

### Data layer
`AppDbContext` inherits from `IdentityDbContext<ApplicationUser>`, owning both Identity
tables and domain tables. **Before writing EF models or LINQ queries, check
`docs/schema.sql`** (regenerate after migrations via `pg_dump --schema-only`).
`__EFMigrationsHistory` is EF Core internal — never modify manually.
Seed data for pizzas is defined in `OnModelCreating` (changing it requires a migration).

Two order entities coexist — know which one you mean:
- `ConfirmedOrder` — the **current** checkout target (has `UserId`, `Status`, `TotalAmount`).
- `Order` — legacy, no user link; not written by any service.
- `OrderDetail` has nullable FKs to both (`OrderId`, `ConfirmedOrderId`). Only the
  `Order` relationship is configured explicitly; `ConfirmedOrder` is by convention.
  `PriceAtPurchase` snapshots the price at checkout.

Existing naming quirks are baked into the schema (`ConfirmedOrder.CreatAt`,
`OrderDetail.id` lowercase). Renaming them requires a new migration — don't "fix" them
casually.

### DTO pattern
- `DTOs/Requests/` — incoming form data (e.g. `AddToCartRequest`)
- `DTOs/Responses/` — outgoing shapes returned by services (e.g. `CartPageResponse`)

Models in `Models/` are EF entities; DTOs/Responses are what controllers pass to views.

### Cart routing (easy to get wrong)
The cart is split across two controllers that share the `/Cart` URL prefix:
- `CartPageController` — the cart **page**: `GET /Cart` (`Index`) and `Remove`.
- `CartController` — `[Route("Cart")]` attribute-routed actions: `POST /Cart/Add`,
  `POST /Cart/UpdateQuantity`. It has **no** `Index` action.

So links/redirects to the cart page must target `CartPage`, e.g.
`RedirectToAction("Index", "CartPage")` / `asp-controller="CartPage"`. Using
`"Cart"` + `"Index"` silently generates a broken link.

Cart items in session hold a full `PizzaResponse` snapshot (incl. price) taken when added;
`GetCartPageModelAsync()` flattens them into `CartPageResponse`/`CartItemDTO` for the view.

### Frontend
Only adding to cart uses **HTMX** (`hx-post="/Cart/Add"` in `Views/Pizzas/Index.cshtml`,
which swaps the returned total count into `#cart-badge`). Quantity changes, remove and
checkout on the cart page are plain form posts followed by redirects/views.
Swagger is enabled at `/swagger` in all environments.

`_Layout.cshtml` and `Checkout/Success.cshtml` link to `Home` and `Order` controllers that
don't exist yet (the README lists "My Orders" and admin views as in development).

### Auth
ASP.NET Identity with `ApplicationUser : IdentityUser`. Login is required for checkout;
the login redirect is `/Identity/Account/Login` (Razor Pages scaffolded by Identity UI).
Password requirements are relaxed (min 6 chars, no digit/uppercase/special required).

### Database connection
Connection string is in `appsettings.Development.json` (port 5435, DB `pizzago_db`).
Npgsql legacy timestamp behavior is enabled globally at startup
(`AppContext.SetSwitch("Npgsql.EnableLegacyTimestampBehavior", true)`).

## Git
- Never commit or push without explicit user approval.
- Stage files explicitly by path — never `git add .` or `git add -A`.
- Never rewrite history (`reset --hard`, `rebase`, `push --force`, `filter-repo`).
- Create a separate branch before any change touching more than ~3 files, a migration,
  or `Program.cs`.