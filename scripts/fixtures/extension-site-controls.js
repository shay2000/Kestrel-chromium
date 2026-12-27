// Locate visible editor controls without mutating permission state or dispatching clicks.
action => {
    if (location.protocol !== "chrome:" || location.hostname !== "extensions") return null;
    const view = document.querySelector("extensions-manager")?.shadowRoot
        ?.querySelector("extensions-detail-view")?.shadowRoot;
    const editor = view?.querySelector("extensions-runtime-host-permissions");
    if (editor?.itemId !== "eimadpbcbfnmbkopoojfekhnkhdbieeh") return null;
    const root = editor.shadowRoot;
    const dialog = root.querySelector("extensions-runtime-hosts-dialog")?.shadowRoot;
    const input = dialog?.querySelector("#input")?.shadowRoot?.querySelector("input");
    const select = root.querySelector("#hostAccess,#newHostAccess");
    const controls = {
        select, input, submit: dialog?.querySelector("#submit"),
        cancel: dialog?.querySelector(".cancel-button"),
        more: root.querySelector(".open-edit-host"),
        edit: root.querySelector(".edit-host"),
        remove: root.querySelector(".remove-host"),
        menuEdit: root.querySelector("#action-menu-edit"),
        menuRemove: root.querySelector("#action-menu-remove")
    };
    if (action === "invalid") return !!input && input.value === "bad host" && controls.submit.disabled;
    if (action === "closed") return !dialog;
    if (action === "usesMenu") return !!controls.more?.getClientRects().length;
    const target = controls[action];
    if (!target || target.disabled || !target.getClientRects().length) return null;
    if (!dialog && !action.startsWith("menu")) target.scrollIntoView({block:"center",behavior:"instant"});
    const rect = target.getBoundingClientRect();
    const x = rect.x + rect.width/2, y = rect.y + rect.height/2;
    const hit = target.getRootNode().elementFromPoint(x, y);
    return target.contains(hit) ? {x,y,mode:select.value} : null;
}
