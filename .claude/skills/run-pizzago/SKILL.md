---
name: run-pizzago
description: Run, start, and build the PizzaGo ASP.NET Core MVC web app
---

PizzaGo — ASP.NET Core MVC (.NET 9) застосунок для замовлення піци, підкріплений PostgreSQL
(Postgres.app, порт 5435). Агентський шлях: запуск у фоні → smoke-тест через `curl` → зупинка.
Окремий driver-скрипт не потрібен — `curl` покриває всю GET-верифікацію.

Усі команди виконуються з `PizzaGo/PizzaGo/` (тека з `PizzaGo.csproj`).

## Prerequisites

- .NET 9 SDK (`dotnet --version` → `9.x`)
- Postgres.app запущений, порт 5435, база `pizzago_db` існує
- `appsettings.Development.json` присутній (gitignored — містить рядок підключення)

## Build

```bash
dotnet build
# Очікується: 0 Error(s), 2 Warning(s) — попередження про nullable, безпечні
```

## Run (agent path)

```bash
# 1. Запуск через Unix-сокет (Host=/tmp обходить TCP security-діалог Postgres.app)
ASPNETCORE_ENVIRONMENT=Development \
  ConnectionStrings__DefaultConnection="Host=/tmp;Port=5435;Database=pizzago_db;Username=postgres" \
  dotnet run --no-launch-profile -- --urls http://localhost:5239 \
  > /tmp/pizzago.log 2>&1 &
PIZZAGO_PID=$!

# 2. Чекаємо готовності
until grep -q "Now listening" /tmp/pizzago.log 2>/dev/null; do sleep 1; done

# 3. Smoke-тести
curl -s -o /dev/null -w "%{http_code}" http://localhost:5239/Pizzas   # → 200
curl -s -o /dev/null -w "%{http_code}" http://localhost:5239/Cart     # → 200
curl -s -o /dev/null -w "%{http_code}" http://localhost:5239/swagger  # → 301

# 4. Перевіряємо вміст — меню піц
curl -s http://localhost:5239/Pizzas | grep -q "Our Pizza Menu" && echo "OK"

# 5. Зупинка
kill $PIZZAGO_PID
```

## Run (human path)

```bash
cd PizzaGo/PizzaGo
dotnet run
# Браузер відкриється на http://localhost:5239
```

## Gotchas

- **Postgres.app і TCP.** Завжди запускай через Unix-сокет (`Host=/tmp;Port=5435`), як
  показано в agent path вище. З Unix-сокетом TCP security-діалог Postgres.app не виникає
  взагалі.

- **`ASPNETCORE_ENVIRONMENT=Development` є обов'язковим.** Без нього застосунок стартує
  у Production-режимі, не завантажує `appsettings.Development.json`, рядок підключення
  відсутній → 500 на всіх маршрутах.

- **`appsettings.Development.json` відсутній у репо.** Файл gitignored. Якщо відсутній —
  застосунок не стартує.

- **Попередження HTTPS-redirect — нешкідливе.** `Failed to determine the https port for
  redirect` у логах при HTTP-запуску не впливає на функціональність.

## Troubleshooting

| Симптом | Рішення |
|---|---|
| 500, лог: `ConnectionString property has not been initialized` | Відсутній `ASPNETCORE_ENVIRONMENT=Development` |
| 500, лог: `Postgres.app rejected "trust" authentication` | Переконайся, що використовується `Host=/tmp` (не `localhost`) у рядку підключення |
| Порт 5239 зайнятий | `kill $(lsof -ti:5239)` |
| `appsettings.Development.json` відсутній | Файл gitignored — отримай у тімейта |
