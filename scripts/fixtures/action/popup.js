(async () => {
    const active = await chrome.tabs.query({active: true, currentWindow: true});
    if (active.length !== 1) throw Error("Expected one active native tab");
    const [tab] = active;
    const badge = await chrome.action.getBadgeText({tabId: tab.id});
    const live = (await chrome.tabs.query({})).map(item => item.id);
    const {events = []} = await chrome.storage.session.get("events");
    const result = await chrome.tabs.sendMessage(tab.id, {
        popup: badge, tabId: tab.id, windowId: tab.windowId, live, events
    });
    document.body.textContent = result === badge ? "Active page " + badge : "Wrong page";
})().catch(error => { document.body.textContent = error.message; });
