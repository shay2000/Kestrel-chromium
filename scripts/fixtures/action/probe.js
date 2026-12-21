// This audit extension is restricted to the disposable loopback server.
async function actionProbe(tab, url) {
    const badge = ({"/second":"B", "/popup":"S", "/preview":"P"})[new URL(url).pathname] || "A";
    const tabId = tab.id;
    const image = new ImageData(16, 16);
    for (let p = 0; p < image.data.length; p += 4)
        image.data.set(badge === "A" ? [0, 90, 180, 255] : [180, 80, 0, 255], p);
    await chrome.action.setIcon({tabId, imageData: image});
    await chrome.action.setBadgeBackgroundColor({tabId, color: badge === "A" ? "#d00000" : "#008800"});
    await chrome.action.setBadgeText({tabId, text: badge});
    if (await chrome.action.getBadgeText({tabId}) !== badge) throw Error("wrong badge");
    const previous = (await chrome.storage.local.get("importAudit")).importAudit === true;
    const command = (await chrome.commands.getAll()).find(item => item.name === "_execute_action");
    return {badge, previous, shortcut: command?.shortcut || "", tabId, windowId: tab.windowId, id: chrome.runtime.id};
}

// Record only native identifiers in the disposable extension's session.
// Serialize writes so consecutive Chromium callbacks retain their delivery order.
let pending = Promise.resolve();
function trace(kind, id, windowId) {
    pending = pending.then(async () => {
        const {events = []} = await chrome.storage.session.get("events");
        events.push([kind, id, windowId]);
        await chrome.storage.session.set({events: events.slice(-64)});
    });
}
chrome.tabs.onCreated.addListener(tab => trace("created", tab.id, tab.windowId));
chrome.tabs.onUpdated.addListener((id, change, tab) => {
    if (change.status) trace(change.status, id, tab.windowId);
});
chrome.tabs.onActivated.addListener(info => trace("activated", info.tabId, info.windowId));
chrome.tabs.onRemoved.addListener((id, info) => trace("removed", id, info.windowId));
