---
name: run-pizzago
description: Start the PizzaGo app locally, smoke-test its GET routes with curl, and stop it. Use whenever you need to run, verify or restart PizzaGo.
---

# Run PizzaGo

PizzaGo is an ASP.NET Core MVC (.NET 9) pizza ordering app backed by PostgreSQL
(Postgres.app, port 5435). Agent path: start in background → smoke-test with curl → stop.
No separate driver script is needed — curl covers all GET verification.

All commands run from the folder that contains `PizzaGo.csproj`.

## Prerequisites

- .NET 9 SDK (`dotnet --version` → `9.x`)
- Postgres.app is running on port 5435, database `pizzago_db` exists
- `appsettings.Development.json` is present (gitignored — holds the connection string)

## Build

```bash
dotnet build
# Currently: 0 Error(s), 2 Warning(s) (nullable) — this is the known baseline.
# If NEW warnings or errors appear — report them to Julia, do not ignore them.
```

## Run (agent path)

Run steps 0–2 in ONE Bash call. Only GET requests in smoke tests — never POST.

Always look up the app by the process that LISTENS on the port (`-sTCP:LISTEN`).
Plain `lsof -ti:5239` also returns clients connected to the port (e.g. a Chrome tab
open on localhost:5239), and killing those PIDs would close the browser.

```bash
# 0. Port must be free
if lsof -ti tcp:5239 -sTCP:LISTEN >/dev/null; then
  echo "Port 5239 busy — stop old instance first: kill \$(lsof -ti tcp:5239 -sTCP:LISTEN)"; exit 1
fi

# 1. Start via Unix socket (Host=/tmp avoids Postgres.app TCP security dialog)
ASPNETCORE_ENVIRONMENT=Development \
  ConnectionStrings__DefaultConnection="Host=/tmp;Port=5435;Database=pizzago_db;Username=postgres" \
  dotnet run --no-launch-profile -- --urls http://localhost:5239 \
  > /tmp/pizzago.log 2>&1 &

# 2. Wait max 60 s; show log on failure
for i in $(seq 1 60); do
  grep -q "Now listening" /tmp/pizzago.log 2>/dev/null && break
  sleep 1
done
grep -q "Now listening" /tmp/pizzago.log || { echo "Did not start in 60 s"; tail -30 /tmp/pizzago.log; exit 1; }
```

```bash
# 3. Smoke tests (GET only)
curl -s -o /dev/null -w "%{http_code}\n" http://localhost:5239/Pizzas   # → 200
curl -s -o /dev/null -w "%{http_code}\n" http://localhost:5239/Cart     # → 200
curl -s -o /dev/null -w "%{http_code}\n" http://localhost:5239/swagger  # → 301
curl -s http://localhost:5239/Pizzas | grep -q "Our Pizza Menu" && echo "OK"
```

```bash
# 4. Stop — always by the LISTENING port (shell variables don't survive between
#    Bash calls, and `dotnet run` leaves the app as a child process)
kill $(lsof -ti tcp:5239 -sTCP:LISTEN) 2>/dev/null; echo "stopped"
```

Always run step 4 when done — never leave the app running in the background.

## Run (human path)

```bash
dotnet run
# Uses the "http" profile from Properties/launchSettings.json:
# ASPNETCORE_ENVIRONMENT=Development, http://localhost:5239, browser opens automatically
```

## Gotchas

- **Postgres.app and TCP.** Always start via the Unix socket (`Host=/tmp;Port=5435`) as
  shown in the agent path above. With the Unix socket, the Postgres.app TCP security
  dialog never appears.
- **`ASPNETCORE_ENVIRONMENT=Development` is required.** Without it the app starts in
  Production mode, does not load `appsettings.Development.json`, the connection string is
  missing → 500 on every route.
- **`appsettings.Development.json` is not in the repo.** The file is gitignored. If it is
  missing, the app won't start. Never create or modify it yourself.
- **HTTPS-redirect warning is harmless.** `Failed to determine the https port for redirect`
  in the logs during an HTTP run does not affect functionality.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `Did not start in 60 s` | Read `tail -30 /tmp/pizzago.log` and explain the cause to Julia |
| 500, log: `ConnectionString property has not been initialized` | `ASPNETCORE_ENVIRONMENT=Development` is missing |
| 500, log: Postgres.app rejected "trust" authentication | Make sure the connection string uses `Host=/tmp` (not `localhost`) |
| DB connection error / socket not found | Postgres.app is not running — ask Julia to start it |
| Port 5239 is busy | `kill $(lsof -ti tcp:5239 -sTCP:LISTEN)` |
| `appsettings.Development.json` is missing | Do not create it — tell Julia |
