import QtQuick
import qs.Services
import "transfer-logic.js" as Logic

// Prepares clipboard drag payloads while the entry is still being held. Image
// drags need an exported file and (for small images) the full base64 entry;
// fetching both in parallel from the start of the long press keeps the native
// drag launch fast and avoids launching after the finger has already lifted.
QtObject {
    id: root

    property bool clipboardAvailable: false
    property int maxEntryBytes: Logic.MAX_ENTRY_BYTES
    property int rawImageMaxBytes: Logic.DEFAULT_DRAG_IMAGE_MAX_BYTES
    property var prepared: ({})
    property var waiters: ({})

    function planFor(entry) {
        return Logic.planDrag(entry, {
            "maxEntryBytes": root.maxEntryBytes,
            "rawImageMaxBytes": root.rawImageMaxBytes
        });
    }

    function _store(id, record) {
        const next = Object.assign({}, root.prepared);
        next[id] = record;
        root.prepared = next;
    }

    function _update(id, fields) {
        const current = root.prepared[id];
        if (!current || current.ready)
            return;
        const updated = Object.assign({}, current, fields);
        updated.ready = updated.exportDone === true && updated.fullDone === true;
        root._store(id, updated);
        if (!updated.ready)
            return;
        const pending = root.waiters[id] || [];
        const nextWaiters = Object.assign({}, root.waiters);
        delete nextWaiters[id];
        root.waiters = nextWaiters;
        for (let i = 0; i < pending.length; i++) {
            try {
                pending[i](updated);
            } catch (error) {}
        }
    }

    function _result(record) {
        if (!record)
            return { "ok": false, "error": "Drag preparation failed" };
        if (record.plan.kind !== "image" && record.plan.needFullEntry === true && record.fullError)
            return { "ok": false, "error": record.fullError };
        if ((record.plan.kind === "files" || record.plan.kind === "image") && record.exportError)
            return { "ok": false, "error": record.exportError };
        if (!record.exportDone || !record.fullDone)
            return { "ok": false, "error": "Drag preparation incomplete" };
        return {
            "ok": true,
            "plan": record.plan,
            "exported": record.exportResult,
            "full": record.fullResult
        };
    }

    function prefetch(entry) {
        if (!entry || entry.id <= 0 || !root.clipboardAvailable)
            return;
        const id = entry.id;
        const existing = root.prepared[id];
        if (existing && existing.entryId === id)
            return;
        const plan = root.planFor(entry);
        if (!plan.ok)
            return;
        const needsExport = plan.kind === "files" || plan.kind === "image";
        const record = {
            "entryId": id,
            "plan": plan,
            "exportDone": !needsExport,
            "fullDone": plan.needFullEntry !== true,
            "exportResult": null,
            "exportError": "",
            "fullResult": null,
            "fullError": "",
            "ready": false
        };
        root._store(id, record);
        if (needsExport) {
            DMSService.sendRequest("clipboard.exportEntryFile", {
                "id": id
            }, function (response) {
                const current = root.prepared[id];
                if (!current || current.entryId !== id)
                    return;
                const ok = response && !response.error && response.result;
                root._update(id, {
                    "exportDone": true,
                    "exportResult": ok ? response.result : null,
                    "exportError": ok ? "" : ((response && response.error) || "could not export file")
                });
            });
        }
        if (plan.needFullEntry === true) {
            DMSService.sendRequest("clipboard.getEntry", {
                "id": id
            }, function (response) {
                const current = root.prepared[id];
                if (!current || current.entryId !== id)
                    return;
                const ok = response && !response.error && response.result;
                root._update(id, {
                    "fullDone": true,
                    "fullResult": ok ? response.result : null,
                    "fullError": ok ? "" : ((response && response.error) || "entry unavailable")
                });
            });
        }
        if (record.exportDone && record.fullDone)
            root._update(id, {});
    }

    function resolve(entry, callback) {
        if (!entry) {
            callback({ "ok": false, "error": "No clipboard entry" });
            return;
        }
        if (!root.clipboardAvailable) {
            callback({ "ok": false, "error": "Clipboard backend is unavailable" });
            return;
        }
        const id = entry.id;
        let record = root.prepared[id];
        if (!record || record.entryId !== id) {
            root.prefetch(entry);
            record = root.prepared[id];
        }
        if (!record) {
            const plan = root.planFor(entry);
            callback({ "ok": false, "error": plan.error || "Cannot drag this entry" });
            return;
        }
        if (record.ready) {
            callback(root._result(record));
            return;
        }
        const nextWaiters = Object.assign({}, root.waiters);
        nextWaiters[id] = (nextWaiters[id] || []).concat([function (readyRecord) {
            callback(root._result(readyRecord));
        }]);
        root.waiters = nextWaiters;
    }

    function discard(id) {
        if (!id || id <= 0)
            return;
        const next = Object.assign({}, root.prepared);
        delete next[id];
        root.prepared = next;
        const nextWaiters = Object.assign({}, root.waiters);
        delete nextWaiters[id];
        root.waiters = nextWaiters;
    }

    function clear() {
        root.prepared = ({});
        root.waiters = ({});
    }
}
