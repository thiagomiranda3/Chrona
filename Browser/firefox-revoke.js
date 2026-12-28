// Firefox timer-only packages have no domain worker. Clear both pairing stores on revocation.
browser.permissions.onRemoved.addListener(change => {
    if (!change.data_collection?.includes("websiteActivity")) return;
    const names = ["timerKey", "timerFavorites"];
    return Promise.all([browser.storage.local.remove(names), browser.storage.session.remove(names)]);
});
