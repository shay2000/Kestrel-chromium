// Exercise Chromium's extension manager in a disposable Store profile.
// No calls from a web page, no grants outside this extension's declared hosts.
async stage => {
    const extensionId = "eimadpbcbfnmbkopoojfekhnkhdbieeh";
    const host = "http://localhost/*";
    if (location.protocol !== "chrome:" || location.hostname !== "extensions")
        throw Error("Expected the extensions manager");
    const api = chrome.developerPrivate;
    const access = async () => {
        const info = await api.getExtensionInfo(extensionId);
        if (info.state !== "ENABLED") throw Error("Dark Reader must remain enabled");
        return info.permissions.runtimeHostPermissions.hostAccess;
    };
    const before = await access();
    if (stage === "withhold") {
        if (before !== "ON_ALL_SITES") throw Error("Unexpected initial access " + before);
        await api.updateExtensionConfiguration({extensionId, hostAccess:"ON_CLICK"});
    } else if (stage === "grant") {
        await api.addHostPermission(extensionId, host);
    } else if (stage === "revoke") {
        await api.removeHostPermission(extensionId, host);
    } else if (stage === "restore") {
        await api.updateExtensionConfiguration({extensionId, hostAccess:"ON_ALL_SITES"});
    } else if (stage !== "restart") {
        throw Error("Unknown stage");
    }
    return await access();
}
