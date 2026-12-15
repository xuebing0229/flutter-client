// Public read-only release gateway. Binding: RELEASES (private Standard R2).
// Each valid request makes at most ONE R2 read. Keep Workers on the Free plan.
const noStore = { "Cache-Control": "no-store" };
const names = new Set([
  "app-internal-arm64-v8a.apk", "app-internal-armeabi-v7a.apk",
  "app-internal-x86_64.apk", "app-windows-internal.zip",
  "app-windows-internal-setup.exe", "app-pwa-internal.zip", "version.json",
]);
// Releases uploaded before version metadata was introduced.
const legacyVersions = { 15: "0.2.2", 16: "0.2.3" };
function downloadDisposition(name, build, object) {
  const version = object.customMetadata?.version || legacyVersions[build];
  const mobile = name.endsWith(".apk");
  const desktop = name === "app-windows-internal-setup.exe";
  if ((!mobile && !desktop) || !/^\d+\.\d+\.\d+(?:-[a-zA-Z0-9.-]+)?$/.test(version || ""))
    return 'attachment; filename="' + name + '"';
  const localized = "冒险者公会" + (mobile ? "手机版" : "电脑版") + version + (mobile ? ".apk" : ".exe");
  const fallback = "AdventurersGuild-" + (mobile ? "Mobile-" : "Windows-") + version + (mobile ? ".apk" : ".exe");
  return 'attachment; filename="' + fallback + '"; filename*=UTF-8\'\'' + encodeURIComponent(localized);
}
export default {
  async fetch(request, env) {
    const path = new URL(request.url).pathname;
    if (request.method !== "GET" && request.method !== "HEAD")
      return new Response(null, { status: 405, headers: { ...noStore, Allow: "GET, HEAD" } });
    if (path === "/health") return new Response("guild-r2-v1", {
      headers: { "Cache-Control": "no-store" },
    });
    const match = /^\/releases\/[1-9][0-9]{0,8}\/([a-z0-9._-]+)$/.exec(path);
    if (path !== "/version.json" && (!match || !names.has(match[1])))
      return new Response("Not found", { status: 404, headers: noStore });
    const key = path.slice(1);
    const headers = new Headers();
    const json = path.endsWith("/version.json");
    headers.set("Cache-Control", json ? "no-store" : "public, max-age=86400, immutable");
    headers.set("X-Content-Type-Options", "nosniff");
    headers.set("Accept-Ranges", "bytes");
    let object;
    try {
      // If-Range isn't needed for immutable per-build keys. Ignore the range
      // when a conditional range is supplied; the client can restart safely.
      object = request.method === "HEAD"
        ? await env.RELEASES.head(key)
        : await env.RELEASES.get(key, request.headers.has("If-Range")
            ? {} : { range: request.headers });
    } catch (e) {
      if (String(e?.message).endsWith("(10039)"))
        return new Response(null, { status: 416, headers: noStore });
      return new Response("Temporarily unavailable", { status: 503, headers: noStore });
    }
    if (!object) return new Response("Not found", { status: 404, headers: noStore });
    headers.set("ETag", object.httpEtag);
    headers.set("Content-Type", json ? "application/json; charset=utf-8" : "application/octet-stream");
    if (!json) headers.set("Content-Disposition", downloadDisposition(match[1], key.split("/")[1], object));
    const range = object.range;
    if (request.method === "GET" && range &&
        (range.offset !== 0 || range.length !== object.size)) {
      headers.set("Content-Range", "bytes " + range.offset + "-" +
        (range.offset + range.length - 1) + "/" + object.size);
      headers.set("Content-Length", String(range.length));
      return new Response(object.body, { status: 206, headers });
    }
    headers.set("Content-Length", String(object.size));
    return new Response(request.method === "HEAD" ? null : object.body, { headers });
  },
};
