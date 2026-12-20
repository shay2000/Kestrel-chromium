(async () => {
    const [tab] = await chrome.tabs.query({active: true, currentWindow: true});
    const badge = await chrome.action.getBadgeText({tabId: tab.id});
    const result = await chrome.tabs.sendMessage(tab.id, {popup: badge});
    document.body.textContent = result === badge ? "Active page " + badge : "Wrong page";
})().catch(error => { document.body.textContent = error.message; });
