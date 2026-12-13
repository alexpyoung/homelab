// Dead man's switch for the homelab. launchctl/com.homelab.heartbeat.plist POSTs /ping every 5 minutes;
// a cron run every 5 minutes emails once when the pings stop and once when they come back.
// Secrets (wrangler secret put): PING_TOKEN, ALERT_TO. ALERT_FROM is a var in wrangler.jsonc.

const STALE_MS = 15 * 60 * 1000;

export default {
  async fetch(request, env) {
    const { pathname } = new URL(request.url);
    if (request.method !== "POST" || pathname !== "/ping") {
      return new Response("Not found", { status: 404 });
    }
    if (request.headers.get("Authorization") !== `Bearer ${env.PING_TOKEN}`) {
      return new Response("Unauthorized", { status: 401 });
    }
    await env.STATE.put("last_ping", String(Date.now()));
    return new Response("ok\n");
  },

  async scheduled(controller, env) {
    const last = Number((await env.STATE.get("last_ping")) ?? 0);
    const down = (await env.STATE.get("down")) !== null;
    const stale = Date.now() - last > STALE_MS;
    if (stale && !down) {
      await notify(env, "homelab is down", `No heartbeat since ${last ? when(last) : "the first deploy"}.`);
      await env.STATE.put("down", String(Date.now()));
    } else if (!stale && down) {
      const since = Number(await env.STATE.get("down"));
      await notify(env, "homelab is back up", `Heartbeat resumed at ${when(last)} (alerted down at ${when(since)}).`);
      await env.STATE.delete("down");
    }
  },
};

function when(ms) {
  return new Date(ms).toLocaleString("en-US", { timeZone: "America/New_York", timeZoneName: "short" });
}

async function notify(env, subject, text) {
  await env.EMAIL.send({ from: env.ALERT_FROM, to: env.ALERT_TO, subject, text });
}
