import fs from "node:fs";
const schema = JSON.parse(
  fs.readFileSync(new URL("../../docs/openapi.json", import.meta.url), "utf8"),
);
const escape = (value) => value.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
const routes = [];
for (const [path, operations] of Object.entries(schema.paths)) {
  const short = path.replace("/api/v1", "");
  if (
    short.startsWith("/auth/") &&
    !["/auth/me", "/auth/sessions", "/auth/sessions/{session_id}"].includes(
      short,
    )
  )
    continue;
  if (short.startsWith("/health/")) continue;
  const parameters = Object.values(operations).flatMap(
    (op) => op.parameters ?? [],
  );
  let pattern = "";
  let cursor = 0;
  for (const match of short.matchAll(/\{([^}]+)\}/g)) {
    pattern += escape(short.slice(cursor, match.index));
    const parameter = parameters.find(
      (p) => p.in === "path" && p.name === match[1],
    );
    let type = parameter?.schema ?? {};
    if (type.$ref) type = schema.components.schemas[type.$ref.split("/").pop()];
    if (type.enum) pattern += "(?:" + type.enum.map(escape).join("|") + ")";
    else if (type.format === "uuid") pattern += "[a-fA-F0-9-]{36}";
    else
      throw new Error("Unsupported proxy parameter " + path + " " + match[1]);
    cursor = match.index + match[0].length;
  }
  pattern += escape(short.slice(cursor));
  routes.push({
    pattern: "^" + pattern + "$",
    methods: Object.keys(operations)
      .filter((x) => ["get", "post", "patch", "put", "delete"].includes(x))
      .map((x) => x.toUpperCase()),
  });
}
fs.writeFileSync(
  new URL("../src/lib/server/proxy-routes.json", import.meta.url),
  JSON.stringify(routes, null, 2) + "\n",
);
