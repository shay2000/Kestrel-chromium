// This audit extension is restricted to the disposable loopback server.
async function actionProbe(tab, url) {
    const badge = new URL(url).pathname === "/second" ? "B" : "A";
    const tabId = tab.id;
    const image = new ImageData(16, 16);
    for (let p = 0; p < image.data.length; p += 4)
        image.data.set(badge === "A" ? [0, 90, 180, 255] : [180, 80, 0, 255], p);
    await chrome.action.setIcon({tabId, imageData: image});
    await chrome.action.setBadgeText({tabId, text: badge});
    if (await chrome.action.getBadgeText({tabId}) !== badge) throw Error("wrong badge");
    const previous = (await chrome.storage.local.get("importAudit")).importAudit === true;
    const command = (await chrome.commands.getAll()).find(item => item.name === "_execute_action");
    return {badge, previous, shortcut: command?.shortcut || "", tabId, windowId: tab.windowId, id: chrome.runtime.id};
}
