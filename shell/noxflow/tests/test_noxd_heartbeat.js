const assert = require("assert");
const fs = require("fs");

const clientQml = fs.readFileSync(require.resolve("../NoxdClient.qml"), "utf8");

function fn(name) {
  const match = new RegExp(
    `function ${name}\\([^)]*\\)\\s*\\{[\\s\\S]*?\\n    \\}`
  ).exec(clientQml);
  assert(match, `NoxdClient must define ${name}()`);
  return match[0];
}

function intProperty(name) {
  const match = new RegExp(`readonly property int ${name}: (\\d+)`).exec(clientQml);
  assert(match, `NoxdClient must define ${name}`);
  return Number(match[1]);
}

// One bounded probe timeout, shorter than the tick interval.
const interval = intProperty("heartbeatIntervalMs");
const probeTimeout = intProperty("heartbeatProbeTimeoutMs");
assert(probeTimeout > 0 && probeTimeout < interval,
  "heartbeat probe timeout must be bounded below the heartbeat interval");
assert(!clientQml.includes("lastPongAt"),
  "heartbeat must not infer misses from idle wall-clock time since the last pong");

// Suspend/event-loop delay detection keeps misses intact and abandons only the
// probe that was waiting across the pause.
const sendHeartbeat = fn("sendHeartbeat");
assert(/elapsed\s*>\s*root\.heartbeatIntervalMs\s*\+\s*root\.heartbeatDelaySlackMs/.test(sendHeartbeat),
  "sendHeartbeat must detect delayed ticks from the wall-clock gap");
assert(sendHeartbeat.includes("root.abandonHeartbeatProbe()"),
  "a delayed tick must abandon any probe caught across the pause");
assert(!/heartbeatMisses\s*=\s*0/.test(sendHeartbeat),
  "a delayed tick must not clear recorded heartbeat misses");
assert(/else if\s*\(root\.heartbeatProbeId !== ""\)\s*\{\s*\/\/[^\n]*\n\s*return;/.test(sendHeartbeat),
  "sendHeartbeat must not stack a second ping while a probe is outstanding");

// One outstanding ping per probe, with a dedicated timeout timer.
const sendProbe = fn("sendHeartbeatProbe");
assert(sendProbe.includes('if (root.heartbeatProbeId !== "") return;'),
  "sendHeartbeatProbe must refuse to send while a probe is pending");
assert(sendProbe.includes('method: "ping"'),
  "sendHeartbeatProbe must pair the ping request with its pending entry");
assert(sendProbe.includes('internal: "heartbeat"'),
  "heartbeat probes must be distinguishable from generic requests");
assert(sendProbe.includes("root.heartbeatProbeTimer.restart()"),
  "each ping must restart its bounded probe timeout");
assert(/property Timer heartbeatProbeTimer: Timer \{[\s\S]*?interval: root\.heartbeatProbeTimeoutMs[\s\S]*?repeat: false/.test(clientQml),
  "heartbeatProbeTimer must use the bounded timeout as a one-shot timer");

// A failed or timed-out probe is a miss, not a pong. A delayed timeout from a
// process pause may discard the probe, but must not reset prior misses.
const failure = fn("handleHeartbeatProbeFailure");
assert(failure.includes("root.noteHeartbeatMiss"),
  "probe error responses must record a missed heartbeat");
assert(!failure.includes("handleHeartbeatPong") && !/heartbeatMisses\s*=\s*0/.test(failure),
  "probe errors must not be treated as pongs");

const timeout = fn("handleHeartbeatProbeTimeout");
assert(timeout.includes("waited > root.heartbeatProbeTimeoutMs + root.heartbeatDelaySlackMs"),
  "a delayed probe timeout must be distinguished from a normal timeout");
assert(timeout.includes("root.sendHeartbeatProbe(now)"),
  "a timeout delayed by a pause must start a fresh bounded probe");
assert(timeout.includes("root.noteHeartbeatMiss(now)"),
  "a probe that exceeded its bounded wait must record a missed heartbeat");
assert(!timeout.includes("handleHeartbeatPong") && !/heartbeatMisses\s*=\s*0/.test(timeout),
  "probe timeouts must not be treated as pongs");

const miss = fn("noteHeartbeatMiss");
assert(miss.includes("root.heartbeatMisses += 1"),
  "noteHeartbeatMiss must increment the missed-probe count");
assert(miss.includes("root.heartbeatMisses >= root.heartbeatMissLimit"),
  "noteHeartbeatMiss must reconnect only after the miss limit");
assert(miss.includes("root.stopHeartbeat()") && miss.includes("root.disconnectSocketDeferred()"),
  "reaching the miss limit must stop the heartbeat and drop the socket");

const pong = fn("handleHeartbeatPong");
assert(pong.includes("root.heartbeatMisses = 0"),
  "only a received pong may clear the missed-probe count");
assert(pong.includes("root.heartbeatProbeId = \"\"") && pong.includes("root.heartbeatProbeTimer.stop()"),
  "a pong must resolve the outstanding probe and its timeout");

// Generic request retry/timeout paths must never replay heartbeat probes.
assert(/method === "subscribe" \|\| method === "ping"/.test(fn("canRetry")),
  "ping must not enter the generic retry policy and subscribe must stay single-shot");

const sweep = fn("sweepTimeouts");
assert(sweep.includes('entry.metadata.internal === "heartbeat"'),
  "sweepTimeouts must skip heartbeat probes");
assert(sweep.indexOf('internal === "heartbeat"') < sweep.indexOf("canRetry("),
  "heartbeat probes must be skipped before the generic retry policy runs");

const resend = fn("resendPendingRequests");
assert(resend.includes('entry.metadata.internal === "heartbeat"'),
  "resendPendingRequests must never replay heartbeat probes");

// Reconnect/resubscription and no-action-replay contracts remain in place.
const connectionChange = fn("handleConnectionChange");
assert(/if \(socket\.connected\)[\s\S]*sendRequest\("get_version"/.test(connectionChange),
  "a new connection must renegotiate and re-subscribe from get_version");
assert(connectionChange.includes("subscriptionId = \"\"") && connectionChange.includes("scheduleReconnect()"),
  "disconnect must clear the subscription and schedule reconnect");
assert(fn("handleState").includes('sendRequest("subscribe"'),
  "the negotiated state handshake must still subscribe");
const canRetry = fn("canRetry");
["bluetooth_pair", "bluetooth_pairing_response", "bluetooth_cancel_pairing",
  "reboot", "power_off", "suspend", "lock"].forEach((action) => {
  assert(canRetry.includes(`actionKey === "${action}"`),
    `canRetry must preserve no-replay for ${action}`);
});

console.log("ok - noxd heartbeat probe, delay, retry and reconnect contracts passed");
