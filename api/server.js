/**
 * The backend every container runs — plain Node, zero dependencies,
 * shaped for a load-balancing lab: each response says WHO served it,
 * HOW MANY requests that server has handled, and HOW MANY are in flight
 * right now (the "busy" count is what makes least_conn and
 * power-of-two-choices *visible* when you probe — steps 07 and 08).
 *
 * One file backs all three containers (api1–api3 in compose.yaml); each
 * takes its identity from env vars instead of three copied files:
 *
 *   NAME     who I am — "api1", "api2", "api3" (response body + startup log)
 *   PORT     listen port inside the container (default 3000)
 *   DELAY_MS artificial per-response delay, default 0 — the lab makes a
 *            backend slow on purpose with `make slow api=api1 ms=2000`
 *            (steps 07 and 11 depend on this)
 *
 * /health is the flippable endpoint the health steps depend on (11 and
 * 12): 200 "ok" by default, 503 "sick" once the marker file exists —
 * `make sick api=api2` touches it, `make heal api=api2` removes it.
 * Instant, no restart (scripts/flip.sh).
 *
 * The response body is deliberately "name first": the lab's probe
 * commands pipe through `cut -d' ' -f1` to count which server handled
 * what.
 *
 * If an X-Forwarded-For header arrives (step 03), it is echoed as a
 * second line — Caddy sets it automatically (and strips spoofed ones),
 * the opposite of nginx's opt-in.
 */
const http = require("http");
const { existsSync } = require("fs");

const name = process.env.NAME ?? "api";
const port = Number(process.env.PORT ?? 3000);
const delayMs = Number(process.env.DELAY_MS ?? 0);

// flipped by scripts/flip.sh — /health answers 503 while it exists
const SICK_MARKER = "/tmp/sick";

let handled = 0;
let busy = 0;

http
  .createServer((req, res) => {
    if (req.url === "/health") {
      // health probe: never delayed, never counted — and flippable
      const healthy = !existsSync(SICK_MARKER);
      const body = healthy ? "ok\n" : "sick\n";
      res.writeHead(healthy ? 200 : 503, { "Content-Type": "text/plain; charset=utf-8" });
      res.end(body);
      return;
    }

    handled += 1;
    busy += 1;
    const count = handled;
    const flying = busy;
    // "close" fires exactly once — after "finish", or on early disconnect
    res.on("close", () => {
      busy -= 1;
    });

    const lines = [`${name} · handled ${count} · busy ${flying}`];
    const xff = req.headers["x-forwarded-for"];
    if (xff) {
      lines.push(`x-forwarded-for: ${xff}`);
    }

    setTimeout(() => {
      res.setHeader("Content-Type", "text/plain; charset=utf-8");
      res.end(`${lines.join("\n")}\n`);
    }, delayMs);
  })
  .listen(port, () => {
    console.info(`${name} up on :${port} · delay ${delayMs}ms`);
  });
