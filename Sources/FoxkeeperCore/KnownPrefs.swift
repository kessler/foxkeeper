import Foundation

/// What Foxkeeper knows about particular Firefox settings. Checked against Firefox 162.
public enum KnownPrefs {
    /// Telemetry switches Firefox itself shares across a profile group. It sets them again after reading
    /// user.js, so they only stay off if they are off in Firefox's shared copy too.
    public static let sharedTelemetry: [String: PrefValue] = [
        "datareporting.healthreport.uploadEnabled": .bool(false),
        "datareporting.usage.uploadEnabled": .bool(false),
        "browser.crashReports.unsubmittedCheck.autoSubmit2": .bool(false),
    ]

    /// Firefox shares this one too, but ignores it without `datareporting.healthreport.uploadEnabled`, and grays out its box
    /// because we turn off Normandy. Warning about it would send people to a box they can't click.
    static let studies = "app.shield.optoutstudies.enabled"

    /// Always written last to every profile's user.js, so no settings file can turn telemetry back on.
    public static let telemetryOff: [String: PrefValue] = sharedTelemetry.merging([
        studies: .bool(false),
        "app.normandy.enabled": .bool(false),
        // "Allow Firefox to improve features… between updates": Mozilla changing settings remotely. On by default, not shared.
        "nimbus.rollouts.enabled": .bool(false),
        "browser.crashReports.unsubmittedCheck.enabled": .bool(false),
        "browser.newtabpage.activity-stream.feeds.telemetry": .bool(false),
        "browser.newtabpage.activity-stream.telemetry": .bool(false),
        "browser.newtabpage.activity-stream.telemetry.privatePing.enabled": .bool(false),
        "browser.search.serpEventTelemetryCategorization.enabled": .bool(false),
        "identity.fxaccounts.telemetry.clientAssociationPing.enabled": .bool(false),
        "identity.fxaccounts.telemetry.clientInfoPing.enabled": .bool(false),
        "nimbus.telemetry.targetingContextEnabled": .bool(false),
        "toolkit.telemetry.archive.enabled": .bool(false),
        "toolkit.telemetry.bhrPing.enabled": .bool(false),
        "toolkit.telemetry.firstShutdownPing.enabled": .bool(false),
        "toolkit.telemetry.newProfilePing.enabled": .bool(false),
        "toolkit.telemetry.server": .string("data:,"),
        "toolkit.telemetry.shutdownPingSender.enabled": .bool(false),
        "toolkit.telemetry.unified": .bool(false),
        "toolkit.telemetry.updatePing.enabled": .bool(false),
        "toolkit.telemetry.user_characteristics_ping.opt-out": .bool(true),
    ]) { a, _ in a }

    /// Plain words for the shared switches, for the warning.
    public static func title(ofSharedTelemetry name: String) -> String {
        switch name {
        case "datareporting.healthreport.uploadEnabled": return "Technical and interaction data"
        case "datareporting.usage.uploadEnabled": return "Daily usage ping"
        case "browser.crashReports.unsubmittedCheck.autoSubmit2": return "Automatic crash reports"
        default: return name
        }
    }

    /// Firefox's own bookkeeping. Setting these can break a profile, so settings files may not contain them.
    public static func isInternal(_ name: String) -> Bool {
        let prefixes = ["toolkit.profiles.", "browser.profiles.", "termsofuse.", "datareporting.policy.", "datareporting.dau.",
                        "toolkit.telemetry.cached", "toolkit.telemetry.previousBuildID", "app.normandy.user_id",
                        "app.update.lastUpdateTime.", "services.sync.client.", "services.sync.username", "identity.fxaccounts.account.",
                        "browser.startup.homepage_override.", "extensions.webextensions.uuids", "extensions.webextensions.ExtensionStorageIDB.migrated."]
        return prefixes.contains(where: name.hasPrefix) || name.lowercased().contains("migrated")
    }

    /// Settings that lower security. Import suggests keeping these to one profile.
    public static func weakensSecurity(_ name: String) -> Bool {
        name.hasPrefix("browser.safebrowsing.") || name.hasPrefix("urlclassifier.")
    }

    /// Counters, dates, caches and window state that Firefox writes for itself. Only used to tidy the import list.
    public static func looksLikeState(_ name: String) -> Bool {
        if isInternal(name) { return true }
        let prefixes = ["app.normandy.", "app.update.background.", "app.update.download.", "app.update.elevate.", "app.update.lockedOut.",
                        "browser.bookmarks.", "browser.contextual-services.", "browser.engagement.", "browser.download.viewableInternally.",
                        "browser.ipProtection.", "browser.laterrun.", "browser.launcherProcess.", "browser.migration.", "browser.ml.linkPreview.onboarding",
                        "browser.newtabpage.activity-stream.impressionId", "browser.newtabpage.pinned", "browser.newtabpage.activity-stream.telemetry.", "browser.newtabpage.storageVersion",
                        "browser.pageActions.", "browser.pagethumbnails.", "browser.proton.", "browser.region.", "browser.rights.",
                        "browser.safebrowsing.provider.", "browser.search.region", "browser.search.totalSearches", "browser.sessionstore.upgradeBackup",
                        "browser.search.serpEventTelemetryCategorization.", "browser.shell.didSkip", "browser.shell.mostRecent", "browser.slowStartup.", "browser.startup.couldRestoreSession.", "browser.tabs.splitview.hasUsed", "browser.theme.",
                        "browser.toolbarbuttons.introduced.", "browser.topsites.contile.", "browser.uiCustomization.", "browser.urlbar.placeholderName",
                        "captchadetection.", "devtools.toolsidebar-", "devtools.toolbox.", "dom.forms.autocomplete.formautofill", "extensions.pictureinpicture.", "distribution.", "doh-rollout.", "dom.push.userAgentID",
                        "extensions.activeThemeID", "extensions.blocklist.", "extensions.databaseSchema", "extensions.getAddons.", "extensions.last",
                        "extensions.pendingOperations", "extensions.quarantinedDomains.list", "extensions.signatureCheckpoint",
                        "extensions.systemAddonSet", "extensions.ui.", "extensions.webcompat.", "extensions.webextensions.",
                        "gecko.handlerService.", "gfx.blacklist.", "gfx-shader-check.", "identity.fxaccounts.", "idle.", "media.gmp", "media.hardware-video-decoding.failed",
                        "messaging-system.", "nimbus.", "pdfjs.enabledCache.", "places.database.", "privacy.purge_trackers.", "privacy.sanitize.pending",
                        "sanity-test.", "security.sandbox.content.tempDirSuffix", "services.", "sidebar.backupState", "sidebar.new-sidebar.has-used",
                        "signon.storage.rust.", "storage.vacuum.", "toolkit.startup.", "toolkit.telemetry.", "trailhead."]
        if prefixes.contains(where: name.hasPrefix) { return true }
        let parts = ["hasmigrated", "migration", "timesshown", "firstcontentshown", "first-seen", "has-used", "lastupdate", "last_update",
                     "nextupdatetime", "impression", "timestamp", "lastchecked", "ever_enabled", "everopened", "panelaccessed", "dismissed",
                     "hasuserinteracted", "restoreattempts", "lastappversion", "lastdailynotification", "cachevalidfor", "lastdir", "lastdate", "lastepoch", "lastcoldstartup", "searchseconds"]
        let lower = name.lowercased()
        return parts.contains(where: lower.contains)
    }
}
