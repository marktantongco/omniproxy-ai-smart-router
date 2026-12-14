// mock-gateway.js — H8/H3 harness: OpenAI-compatible /v1/models stub.
// Re-reads catalog.json per request so the orchestrator can mutate the
// catalog mid-run (simulating an upstream model removal → ghost).
// Logs method/path/User-Agent/Authorization per request (H8 evidence).
const http = require("node:http");
const fs = require("node:fs");
const path = require("node:path");
const PORT = 9515;
const CATALOG = path.join(__dirname, "catalog.json");

const srv = http.createServer((req, res) => {
  console.log(
    `[gateway] ${req.method} ${req.url} UA="${req.headers["user-agent"] ?? "-"}" ` +
      `auth="${req.headers.authorization ? "present" : "-"}"`
  );
  if (req.url === "/v1/models") {
    let cat;
    try {
      cat = JSON.parse(fs.readFileSync(CATALOG, "utf8"));
    } catch {
      cat = { models: [] };
    }
    res.writeHead(200, { "content-type": "application/json" });
    res.end(
      JSON.stringify({
        object: "list",
        data: (cat.models ?? []).map((id) => ({
          id,
          object: "model",
          owned_by: "mock",
        })),
      })
    );
    return;
  }
  res.writeHead(404, { "content-type": "application/json" });
  res.end(JSON.stringify({ error: { message: "not found" } }));
});

srv.listen(PORT, "127.0.0.1", () =>
  console.log(`[gateway] listening on 127.0.0.1:${PORT}`)
);
