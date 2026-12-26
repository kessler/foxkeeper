import Foundation

/// Every setting on Firefox 162's settings pages, page by page, with Firefox's names. What each control really changes was
/// recorded by flipping it in a running Firefox. `CatalogTests` and `FirefoxE2ETests` fail when Firefox has one that is
/// neither here nor in `leftOut`.
extension Catalog {
    public static let items: [Item] = homeItems + searchItems + privacyItems + trackingItems + proxyItems + passwordItems + appearanceItems + downloadItems
        + tabItems + accessibilityItems + languageItems + aiItems + permissionItems + aboutItems + configItems

    private static let homeItems: [Item] = [
        toggle(.home, "startup-restore-windows-and-tabs", "Open previous windows and tabs", "browser.startup.page", on: .int(3), off: .int(1)),
        toggle(.home, "windows-launch-on-login-open-new-tab", "Also open a new tab", "browser.sessionstore.newTabOnRestore", in: "With previous tabs"),
        toggle(.home, "always-check-default", "Always check if Firefox is your default browser", "browser.shell.checkDefaultBrowser"),
        choice(.home, "home-homepage-new-windows", "New windows", "browser.startup.homepage",
               [("home-mode-choice-default-fx", "Firefox Home (Default)", .string("about:home")), ("home-mode-choice-blank", "Blank Page", .string("chrome://browser/content/blanktab.html"))],
               "The page a new window opens with. For several pages, put a | between their addresses.", typed: Name(id: "home-mode-choice-custom", fallback: "Custom URLs…"), covers: ["home-custom-homepage-address"]),
        choice(.home, "home-homepage-new-tabs", "New tabs", "browser.newtabpage.enabled",
               [("home-mode-choice-default-fx", "Firefox Home (Default)", .bool(true)), ("home-mode-choice-blank", "Blank Page", .bool(false))], "The page a new tab opens with."),
        toggle(.home, "newtab-custom-shortcuts-toggle", "Shortcuts", "browser.newtabpage.activity-stream.feeds.topsites", in: "Firefox Home"),
        toggle(.home, nil, "Sponsored shortcuts", "browser.newtabpage.activity-stream.showSponsoredTopSites", in: "Firefox Home"),
        toggle(.home, "newtab-custom-stories-toggle", "Recommended stories", "browser.newtabpage.activity-stream.feeds.section.topstories", in: "Firefox Home"),
        toggle(.home, nil, "Sponsored stories", "browser.newtabpage.activity-stream.showSponsored", in: "Firefox Home"),
        toggle(.home, "newtab-custom-weather-toggle", "Weather", "browser.newtabpage.activity-stream.showWeather", in: "Firefox Home"),
    ]

    private static let searchItems: [Item] = [
        toggle(.search, "search-show-search-term-option-2", "Show search terms in the address bar on results pages", "browser.urlbar.showSearchTerms.enabled"),
        toggle(.search, "search-separate-default-engine-2", "Use a different default search engine in private windows", "browser.search.separatePrivateDefault.enabled"),
        toggle(.search, "search-show-suggestions-option", "Show search suggestions", "browser.search.suggest.enabled"),
        toggle(.search, "search-show-suggestions-url-bar-option", "Show search suggestions in address bar results", "browser.urlbar.suggest.searches"),
        toggle(.search, "search-show-suggestions-above-history-option-2", "Show search suggestions before browsing history in address bar results", "browser.urlbar.showSearchSuggestionsFirst"),
        toggle(.search, "search-show-suggestions-private-windows-2", "Search suggestions in private windows", "browser.search.suggest.enabled.private"),
        toggle(.search, "addressbar-locbar-showtrendingsuggestions-option-2", "Trending search suggestions", "browser.urlbar.suggest.trending"),
        toggle(.search, "addressbar-locbar-showrecentsearches-option-2", "Recent searches", "browser.urlbar.suggest.recentsearches", in: "Address bar"),
        toggle(.search, "addressbar-locbar-history-option", "Browsing history", "browser.urlbar.suggest.history", in: "Address bar"),
        toggle(.search, "addressbar-locbar-bookmarks-option", "Bookmarks", "browser.urlbar.suggest.bookmark", in: "Address bar"),
        toggle(.search, "addressbar-locbar-clipboard-option", "Clipboard", "browser.urlbar.suggest.clipboard", in: "Address bar"),
        toggle(.search, "addressbar-locbar-openpage-option", "Open tabs", "browser.urlbar.suggest.openpage", in: "Address bar"),
        toggle(.search, "addressbar-locbar-shortcuts-option", "Shortcuts", "browser.urlbar.suggest.topsites", in: "Address bar"),
        toggle(.search, "addressbar-locbar-engines-option-1", "Suggest search engines to use", "browser.urlbar.suggest.engines", in: "Address bar"),
        toggle(.search, "addressbar-locbar-quickactions-option", "Quick actions", "browser.urlbar.suggest.quickactions", in: "Address bar"),
        toggle(.search, "addressbar-locbar-suggest-all-option-2", "Suggestions from Firefox", "browser.urlbar.suggest.quicksuggest.all", in: "Address bar"),
        toggle(.search, "addressbar-locbar-suggest-sponsored-option-2", "Suggestions from sponsors", "browser.urlbar.suggest.quicksuggest.sponsored", in: "Address bar"),
        toggle(.search, "addressbar-firefox-suggest-online", "Retrieve suggestions from Mozilla as you type", "browser.urlbar.quicksuggest.online.enabled", in: "Address bar"),
        toggle(.search, "addressbar-locbar-suggest-temporal-seasonal-option", "Seasonal search suggestions", "browser.urlbar.suggest.temporal.seasonal", in: "Address bar"),
        toggle(.search, "addressbar-skip-result-menu-on-tab", "Skip the results menu when using the tab key to move focus", "browser.urlbar.resultMenu.keyboardAccessible", on: .bool(false), off: .bool(true)),
    ]

    /// Firefox puts these back at every start unless the level is "Custom", so they come with it, and the two real levels clear them.
    private static let trackingItems: [Item] = {
        var items = trackingList
        let level = "browser.contentblocking.category"
        for i in items.indices where items[i].detail == custom { for o in items[i].options.indices { items[i].options[o].also = [level: .string("custom")] } }
        let single: [String: PrefValue?] = Dictionary(uniqueKeysWithValues: items.filter { $0.detail == custom }.flatMap(\.prefs).map { ($0, nil) })
        for o in items[0].options.indices { items[0].options[o].also = single }
        return items
    }()
    private static let trackingList: [Item] = [
        Item(page: .privacy, name: Name(id: "preferences-etp-status-header", fallback: "Enhanced Tracking Protection"), detailID: "preferences-etp-status-header", detail: nil,
             prefs: ["browser.contentblocking.category"] + strict.keys.filter { $0 != "browser.contentblocking.category" }.sorted(), kind: .choice,
             options: [Option(name: Name(id: "preferences-etp-level-standard", fallback: "Standard (default)"), values: standard.mapValues { $0 }),
                       Option(name: Name(id: "preferences-etp-level-strict", fallback: "Strict"), values: strict.mapValues { $0 })]),
        toggle(.privacy, "content-blocking-baseline-exceptions-3", "Fix major site issues (recommended)", "privacy.trackingprotection.allow_list.baseline.enabled"),
        toggle(.privacy, "content-blocking-convenience-exceptions-3", "Fix minor site issues", "privacy.trackingprotection.allow_list.convenience.enabled"),
        choice(.privacy, "preferences-etp-custom-cookie-behavior", "Cookies", "network.cookie.cookieBehavior",
               [("preferences-etp-custom-cookie-behavior-accept-all", "Allow all cookies", .int(0)),
                ("preferences-etp-custom-cookie-behavior-block-cross-site-tracking-cookies", "Block cross-site tracking cookies", .int(4)),
                ("preferences-etp-custom-cookie-behavior-isolate-cross-site-cookies", "Isolate cross-site cookies", .int(5)),
                ("preferences-etp-custom-cookie-behavior-block-unvisited", "Block cookies from unvisited websites", .int(3)),
                ("preferences-etp-custom-cookie-behavior-block-all-cross-site-cookies", "Block all cross-site cookies (may cause websites to break)", .int(1)),
                ("preferences-etp-custom-cookie-behavior-block-all", "Block all cookies (will cause websites to break)", .int(2))], custom, covers: ["preferences-etp-custom-cookies-enabled"]),
        toggle(.privacy, "preferences-etp-custom-crypto-mining-protection-enabled", "Cryptominers", "privacy.trackingprotection.cryptomining.enabled", in: "Block", custom),
        toggle(.privacy, "preferences-etp-custom-known-fingerprinting-protection-enabled", "Known fingerprinters", "privacy.trackingprotection.fingerprinting.enabled", in: "Block", custom),
        many(.privacy, nil, "Tracking content in private windows",
             on: ["privacy.trackingprotection.pbmode.enabled": .bool(true), "privacy.trackingprotection.emailtracking.pbmode.enabled": .bool(true)],
             off: ["privacy.trackingprotection.pbmode.enabled": .bool(false), "privacy.trackingprotection.emailtracking.pbmode.enabled": .bool(false)],
             prefs: ["privacy.trackingprotection.pbmode.enabled", "privacy.trackingprotection.emailtracking.pbmode.enabled"], in: "Block", custom,
             covers: ["preferences-etp-custom-tracking-protection-enabled"]),
        toggle(.privacy, nil, "Suspected fingerprinters in private windows", "privacy.fingerprintingProtection.pbmode", in: "Block", custom,
               covers: ["preferences-etp-custom-suspect-fingerprinting-protection-enabled"]),
        toggle(.privacy, "preferences-etp-tracker-count-enabled", "Show trackers blocked in address bar", "browser.urlbar.trackerCount.enabled"),
    ]
    private static let custom = "Part of Enhanced Tracking Protection. Changing it makes that level “Custom”, as in Firefox."

    private static let privacyItems: [Item] = [
        toggle(.privacy, "global-privacy-control-description", "Tell websites not to sell or share my data", "privacy.globalprivacycontrol.enabled"),
        toggle(.privacy, "preferences-privacy-relay-available", "Suggest Firefox Relay email masks", "signon.firefoxRelay.feature", on: .string("available"), off: .string("disabled")),
        toggle(.privacy, "history-private-browsing-permanent", "Always use private browsing mode", "browser.privatebrowsing.autostart", "Firefox then keeps no history, and closes without remembering your tabs."),
        toggle(.privacy, "history-remember-browser-option", "Remember browsing and download history", "places.history.enabled"),
        toggle(.privacy, "history-remember-search-option", "Remember search and form history", "browser.formfill.enable"),
        toggle(.privacy, "history-clear-on-close-option", "Clear history when Firefox closes", "privacy.sanitize.sanitizeOnShutdown", "Clears what is on in the “When Firefox closes” settings below. Clearing browsing history also clears the tabs to reopen."),
        toggle(.privacy, "item-history-and-downloads2", "Browsing and downloads history", "privacy.clearOnShutdown_v2.browsingHistoryAndDownloads", in: closing, onlyWhenClearing),
        toggle(.privacy, "item-cookies-site-data", "Cookies and site data", "privacy.clearOnShutdown_v2.cookiesAndStorage", in: closing, "Signs you out of websites. " + onlyWhenClearing),
        toggle(.privacy, "item-cached-content2", "Temporary files", "privacy.clearOnShutdown_v2.cache", in: closing, onlyWhenClearing),
        toggle(.privacy, "item-formdata-prefs", "Saved form info", "privacy.clearOnShutdown_v2.formdata", in: closing, onlyWhenClearing),
        toggle(.privacy, "item-site-prefs", "Site settings", "privacy.clearOnShutdown_v2.siteSettings", in: closing, onlyWhenClearing),
        many(.privacy, "security-enable-safe-browsing", "Block dangerous and deceptive content",
             on: ["browser.safebrowsing.malware.enabled": .bool(true), "browser.safebrowsing.phishing.enabled": .bool(true)],
             off: ["browser.safebrowsing.malware.enabled": .bool(false), "browser.safebrowsing.phishing.enabled": .bool(false)],
             prefs: ["browser.safebrowsing.malware.enabled", "browser.safebrowsing.phishing.enabled"], detailID: "security-safe-browsing-warning"),
        toggle(.privacy, "security-block-downloads", "Block dangerous downloads", "browser.safebrowsing.downloads.enabled"),
        many(.privacy, "security-block-uncommon-software", "Warn you about unwanted and uncommon software",
             on: ["browser.safebrowsing.downloads.remote.block_potentially_unwanted": .bool(true), "browser.safebrowsing.downloads.remote.block_uncommon": .bool(true), "urlclassifier.malwareTable": nil],
             off: ["browser.safebrowsing.downloads.remote.block_potentially_unwanted": .bool(false), "browser.safebrowsing.downloads.remote.block_uncommon": .bool(false),
                   "urlclassifier.malwareTable": .string("goog-malware-proto,moztest-harmful-simple,moztest-malware-simple")],
             prefs: ["browser.safebrowsing.downloads.remote.block_potentially_unwanted", "browser.safebrowsing.downloads.remote.block_uncommon", "urlclassifier.malwareTable"], "Checks downloaded programs before you open them."),
        httpsOnly,
        encryptedDNS,
        value(.privacy, nil, "DNS over HTTPS provider", "network.trr.uri", "The address of the service that looks up sites for you.", covers: ["preferences-doh-select-resolver-label", "preferences-doh-custom-provider-label"]),
        toggle(.privacy, "privacy-panel-breach-alerts", "Show breach messages", "browser.urlbar.trustPanel.breachAlerts"),
        toggle(.privacy, "certs-thirdparty-toggle", "Allow Firefox to automatically trust third-party root certificates you install", "security.enterprise_roots.enabled"),
        toggle(.privacy, "ip-protection-autostart-checkbox", "When I open Firefox", "browser.ipProtection.autoStartEnabled", in: "Turn on Firefox's VPN", "Only if you use Firefox's own VPN."),
        toggle(.privacy, "ip-protection-autostart-private-checkbox", "In private windows", "browser.ipProtection.autoStartPrivateEnabled", in: "Turn on Firefox's VPN", "Only if you use Firefox's own VPN."),
    ]
    private static let closing = "When Firefox closes, clear", onlyWhenClearing = "Only if “Clear history when Firefox closes” is on."

    private static let proxyItems: [Item] = [
        choice(.privacy, "network-proxy-group2", "Proxy settings", "network.proxy.type",
               [("connection-proxy-option-no", "No proxy", .int(0)), ("connection-proxy-option-auto", "Auto-detect proxy settings for this network", .int(4)),
                ("connection-proxy-option-system", "Use system proxy settings", .int(5)), ("connection-proxy-option-manual", "Manual proxy configuration", .int(1)),
                ("connection-proxy-autotype", "Automatic proxy configuration URL", .int(2))]),
        value(.privacy, "connection-proxy-http", "HTTP Proxy", "network.proxy.http"),
        value(.privacy, "connection-proxy-http-port", "Port", "network.proxy.http_port", in: "HTTP Proxy"),
        toggle(.privacy, "connection-proxy-https-sharing", "Also use this proxy for HTTPS", "network.proxy.share_proxy_settings", in: "HTTP Proxy", "Set the HTTPS proxy to the same address too: Firefox's own window does both at once."),
        value(.privacy, "connection-proxy-https", "HTTPS Proxy", "network.proxy.ssl"),
        value(.privacy, "connection-proxy-ssl-port", "Port", "network.proxy.ssl_port", in: "HTTPS Proxy"),
        value(.privacy, "connection-proxy-socks", "SOCKS Host", "network.proxy.socks"),
        value(.privacy, "connection-proxy-socks-port", "Port", "network.proxy.socks_port", in: "SOCKS Host"),
        choice(.privacy, nil, "SOCKS version", "network.proxy.socks_version", [("connection-proxy-socks4", "SOCKS v4", .int(4)), ("connection-proxy-socks5", "SOCKS v5", .int(5))]),
        toggle(.privacy, "connection-proxy-socks4-remote-dns", "Proxy DNS when using SOCKS v4", "network.proxy.socks_remote_dns"),
        toggle(.privacy, "connection-proxy-socks-remote-dns", "Proxy DNS when using SOCKS v5", "network.proxy.socks5_remote_dns"),
        value(.privacy, nil, "Proxy configuration URL", "network.proxy.autoconfig_url", "For “Automatic proxy configuration URL”."),
        value(.privacy, "connection-proxy-noproxy", "No proxy for", "network.proxy.no_proxies_on", "Addresses separated by commas. Example: .mozilla.org, .net.nz, 192.168.1.0/24"),
        toggle(.privacy, "connection-proxy-option-wpad", "Use system Web Proxy Auto-Discovery setting", "network.proxy.system_wpad"),
        toggle(.privacy, "connection-proxy-autologin-checkbox", "Do not prompt for authentication if password is saved", "signon.autologin.proxy", in: "Proxy"),
    ]

    private static let passwordItems: [Item] = [
        toggle(.passwords, "forms-ask-to-save-passwords", "Ask to save passwords", "signon.rememberSignons"),
        toggle(.passwords, "forms-fill-usernames-and-passwords-2", "Save and autofill usernames and passwords", "signon.autofillForms"),
        toggle(.passwords, "forms-suggest-passwords", "Suggest strong passwords", "signon.generation.enabled"),
        toggle(.passwords, "forms-breach-alerts", "Show alerts about passwords for breached websites", "signon.management.page.breach-alerts.enabled"),
        toggle(.passwords, "autofill-payment-methods-checkbox-message-2", "Save and autofill payment info", "extensions.formautofill.creditCards.enabled"),
        toggle(.passwords, "autofill-payment-methods-save-security-codes-checkbox", "Save security codes", "extensions.formautofill.creditCards.cvv.enabled", in: "Payment info"),
        toggle(.passwords, "autofill-addresses-checkbox-message", "Save and autofill addresses", "extensions.formautofill.addresses.enabled"),
        toggle(.passwords, "autofill-personal-info-checkbox-message", "Save and autofill personal info", "extensions.formautofill.passports.enabled", notYet),
    ]
    private static let notYet = "Firefox doesn't show this one to everyone yet."

    private static let appearanceItems: [Item] = [
        choice(.appearance, "web-appearance-group", "Website appearance", "layout.css.prefers-color-scheme.content-override",
               [("preferences-web-appearance-choice-auto3", "System", .int(2)), ("preferences-web-appearance-choice-light2", "Light", .int(1)), ("preferences-web-appearance-choice-dark2", "Dark", .int(0))]),
        choice(.appearance, "appearance-window-density-group", "Window density", "browser.uidensity",
               [("appearance-window-density-automatic-no-touch", "Automatic (default)", nil), ("appearance-window-density-standard", "Standard", .int(0)), ("appearance-window-density-compact", "Compact", .int(1)),
                ("appearance-window-density-touch", "Touch", .int(2))]),
    ]

    private static let downloadItems: [Item] = [
        toggle(.downloads, "download-always-ask-where2", "Ask where to save files before downloading", "browser.download.useDownloadDir", on: .bool(false), off: .bool(true)),
        many(.downloads, "download-private-browsing-delete2", "Delete private window downloads on close",
             on: ["browser.download.deletePrivate": .bool(true), "browser.download.deletePrivate.chosen": .bool(true)], off: ["browser.download.deletePrivate": .bool(false), "browser.download.deletePrivate.chosen": nil],
             prefs: ["browser.download.deletePrivate", "browser.download.deletePrivate.chosen"]),
        choice(.downloads, "applications-setting-new-file-types", "What should Firefox do with other files?", "browser.download.always_ask_before_handling_new_types",
               [("applications-save-for-new-types2", "Automatically save files", .bool(false)), ("applications-ask-before-handling2", "Ask to open or save files", .bool(true))]),
    ]

    private static let tabItems: [Item] = [
        toggle(.tabs, "browser-layout-vertical-tabs2", "Vertical tabs", "sidebar.verticalTabs", "Tabs on the side, in the sidebar.", covers: ["browserLayoutRadioGroup"]),
        toggle(.tabs, "open-new-link-as-tabs", "Open links in tabs instead of new windows", "browser.link.open_newwindow", on: .int(3), off: .int(2)),
        toggle(.tabs, "switch-to-new-tabs-2", "When opening links or media in a new tab, switch to it immediately", "browser.tabs.loadInBackground", on: .bool(false), off: .bool(true)),
        toggle(.tabs, "open-external-link-next-to-active-tab", "Open links from apps next to your active tab", "browser.link.open_newwindow.override.external", on: .int(7), off: .int(-1)),
        toggle(.tabs, "warn-on-open-many-tabs", "Warn you when opening multiple tabs might slow down Firefox", "browser.tabs.warnOnOpen"),
        toggle(.tabs, "ctrl-tab-recently-used-order", "Ctrl+Tab cycles through tabs in recently used order", "browser.ctrlTab.sortByRecentlyUsed"),
        toggle(.tabs, "settings-tabs-show-image-in-preview", "Show an image preview when you hover on a tab", "browser.tabs.hoverPreview.showThumbnails"),
        toggle(.tabs, "settings-tabs-drag-to-create-tab-groups", "Drag tabs together to create tab groups", "browser.tabs.dragDrop.createGroup.enabled"),
        toggle(.tabs, "settings-tabs-show-group-and-tab-suggestions", "Use AI to suggest tabs and a name for tab groups", "browser.tabs.groups.smart.userEnabled"),
        toggle(.tabs, "browser-containers-enabled-2", "Use Container Tabs", "privacy.userContext.enabled"),
        toggle(.tabs, "containers-new-tab-check3", "Select a container for each new tab", "privacy.userContext.newTabContainerOnLeftClick.enabled"),
        toggle(.tabs, "containers-external-links-check", "Don’t use containers for links opened from external apps", "browser.link.force_default_user_context_id_for_external_opens"),
        toggle(.tabs, "ask-on-close-multiple-tabs", "Ask before closing multiple tabs", "browser.tabs.warnOnClose"),
        toggle(.tabs, nil, "Ask before quitting with ⌘Q", "browser.warnOnQuitShortcut", covers: ["ask-on-quit-with-key"]),
        toggle(.tabs, "browsing-use-cursor-navigation", "Always use the cursor keys to navigate within pages", "accessibility.browsewithcaret"),
        toggle(.tabs, "browsing-search-on-start-typing", "Search for text when you start typing", "accessibility.typeaheadfind"),
        toggle(.tabs, "link-preview-settings-enable", "Enable link previews", "browser.ml.linkPreview.enabled"),
        toggle(.tabs, "link-preview-settings-key-points", "Allow AI to read the beginning of the page and generate key points", "browser.ml.linkPreview.optin", in: "Link previews"),
        toggle(.tabs, "link-preview-settings-long-press", "Shortcut: Click and hold the link for 1 second (long press)", "browser.ml.linkPreview.longPress", in: "Link previews"),
        toggle(.tabs, "highlight-to-search-settings-enable", "Show actions menu when selecting text", "browser.highlightToSearch.enabled"),
        toggle(.tabs, "highlight-to-search-settings-ask-generic", "Ask AI", "browser.ml.chat.shortcuts", in: "Actions menu"),
        toggle(.tabs, "highlight-to-search-settings-search", "Search", "browser.highlightToSearch.search.enabled", in: "Actions menu"),
        toggle(.tabs, "highlight-to-search-settings-copy", "Copy", "browser.highlightToSearch.copy.enabled", in: "Actions menu"),
        toggle(.tabs, "browsing-picture-in-picture-toggle-enabled-2", "Use Picture-in-Picture", "media.videocontrols.picture-in-picture.video-toggle.enabled"),
        toggle(.tabs, "browsing-picture-in-picture-enable-when-switching-tabs", "Keep playing videos in Picture-in-Picture when switching tabs", "media.videocontrols.picture-in-picture.enable-when-switching-tabs.enabled"),
        toggle(.tabs, "play-drm-content", "Play DRM-controlled content", "media.eme.enabled"),
        toggle(.tabs, "performance-use-recommended-settings-checkbox-2", "Use recommended performance settings", "browser.preferences.defaultPerformanceSettings.enabled"),
        toggle(.tabs, "performance-allow-hw-accel", "Use hardware acceleration when available", "layers.acceleration.disabled", on: .bool(false), off: .bool(true)),
        toggle(.tabs, "browsing-cfr-recommendations", "Recommend extensions as you browse", "browser.newtabpage.activity-stream.asrouter.userprefs.cfr.addons"),
        toggle(.tabs, "browsing-cfr-features", "Recommend features as you browse", "browser.newtabpage.activity-stream.asrouter.userprefs.cfr.features"),
    ]

    private static let accessibilityItems: [Item] = [
        toggle(.accessibility, "preferences-zoom-text-only", "Zoom text only", "browser.zoom.full", on: .bool(false), off: .bool(true)),
        value(.accessibility, "preferences-fonts-family", "Font family", "font.name.serif.x-western", "A font on this Mac, for Latin text. Leave it empty for Firefox's default."),
        value(.accessibility, "preferences-fonts-size", "Font size", "font.size.variable.x-western", "For Latin text."),
        value(.accessibility, "fonts-minsize", "Minimum font size", "font.minimum-size.x-western", "For Latin text. 0 means none."),
        toggle(.accessibility, nil, "Allow pages to choose their own fonts", "browser.display.use_document_fonts", on: .int(1), off: .int(0)),
        choice(.accessibility, "preferences-contrast-control-radio-group", "Override colors", "browser.display.document_color_use",
               [("preferences-contrast-control-use-platform-settings", "Automatic (use system settings)", .int(0)), ("preferences-contrast-control-off", "Off", .int(1)), ("preferences-contrast-control-custom", "Custom", .int(2))]),
        value(.accessibility, "colors-text", "Text", "browser.display.foreground_color", colors, in: "Color"),
        value(.accessibility, "colors-text-background", "Background", "browser.display.background_color", colors, in: "Color"),
        value(.accessibility, "colors-links-unvisited", "Unvisited Links", "browser.anchor_color", colors, in: "Color"),
        value(.accessibility, "colors-links-visited", "Visited Links", "browser.visited_color", colors, in: "Color"),
        toggle(.accessibility, "browsing-use-full-keyboard-navigation", "Use the tab key to move focus between form controls and links", "accessibility.tabfocus", on: .int(7), off: .int(1)),
        toggle(.accessibility, "browsing-media-control", "Control media via keyboard, headset, or virtual interface", "media.hardwaremediakeys.enabled"),
        toggle(.accessibility, "browsing-use-autoscroll", "Use autoscrolling", "general.autoScroll"),
        toggle(.accessibility, "browsing-use-smooth-scrolling", "Use smooth scrolling", "general.smoothScroll"),
        toggle(.accessibility, "browsing-always-underline-links", "Always underline links", "layout.css.always_underline_links"),
    ]
    private static let colors = "Written like #0000EE. Websites only use it if “Override colors” is Custom."

    private static let languageItems: [Item] = [
        value(.languages, nil, "Website languages", "intl.accept_languages", "The languages you'd like websites to use, best first. Example: en-US, en, de", covers: ["websiteLanguagePicker"]),
        toggle(.languages, nil, "Use your Mac's settings to format dates, times, numbers and measurements", "intl.regional_prefs.use_os_locales", covers: ["use-system-locale"]),
        toggle(.languages, "check-user-spelling", "Check your spelling as you type", "layout.spellcheckDefault", on: .int(1), off: .int(0)),
        toggle(.languages, "settings-translations-offer-to-translate-label", "Offer full page translation", "browser.translations.automaticallyPopup"),
        value(.languages, "settings-translations-subpage-always-translate-header", "Always translate these languages", "browser.translations.alwaysTranslateLanguages", "Language codes, separated by commas.", covers: ["translationsAlwaysTranslateLanguagesSelect"]),
        value(.languages, "settings-translations-subpage-never-translate-header", "Never translate these languages", "browser.translations.neverTranslateLanguages", "Language codes, separated by commas.", covers: ["translationsNeverTranslateLanguagesSelect"]),
    ]

    private static let permissionItems: [Item] = [
        many(.permissions, "permissions-block-popups2", "Block pop-ups and third-party redirects",
             on: ["dom.disable_open_during_load": .bool(true), "dom.security.framebusting_intervention.enabled": .bool(true)], off: ["dom.disable_open_during_load": .bool(false), "dom.security.framebusting_intervention.enabled": .bool(false)],
             prefs: ["dom.disable_open_during_load", "dom.security.framebusting_intervention.enabled"]),
        toggle(.permissions, "permissions-addon-install-warning3", "Show warning when websites try to install extensions", "xpinstall.whitelist.required"),
        toggle(.permissions, "permissions-allow-app-links", "Allow sites to ask to open app links.", "permissions.default.register-protocol-handler", on: .int(0), off: .int(2)),
        choice(.permissions, "permissions-autoplay2", "Autoplay", "media.autoplay.default",
               [("permissions-capabilities-autoplay-allow", "Allow Audio and Video", .int(0)), ("permissions-capabilities-autoplay-block", "Block Audio", .int(1)), ("permissions-capabilities-autoplay-blockall", "Block Audio and Video", .int(5))]),
        ask("permissions-site-notification-disable-label", "Block new requests asking to allow notifications", "desktop-notification"),
        ask("permissions-site-location-disable-label", "Block new requests asking to access your location", "geo"),
        ask("permissions-site-camera-disable-label", "Block new requests asking to access your camera", "camera"),
        ask("permissions-site-microphone-disable-label", "Block new requests asking to access your microphone", "microphone"),
        ask("permissions-site-localhost-disable-label", "Block new requests to access to apps and services on this device", "loopback-network"),
        ask("permissions-site-local-network-disable-label", "Block new requests to access apps and services on devices connected to your Wi-Fi or local network.", "local-network"),
        ask("permissions-site-xr-disable-label", "Block new requests asking to access your virtual reality devices", "xr"),
    ]
    private static func ask(_ id: String, _ name: String, _ kind: String) -> Item {
        toggle(.permissions, id, name, "permissions.default." + kind, on: .int(2), off: .int(0), "Websites you already allowed keep their permission.")
    }

    private static let aboutItems: [Item] = [
        toggle(.about, "update-application-auto-2", "Automatically install updates (recommended)", "app.update.auto", covers: ["update-application-radio-group"]),
    ]

    private static let configItems: [Item] = [
        toggle(.config, nil, "Shorten addresses in the address bar", "browser.urlbar.trimURLs", "Hides https:// and the slash at the end."),
        choice(.config, nil, "Bookmarks toolbar", "browser.toolbars.bookmarks.visibility",
               [(nil, "Always", .string("always")), (nil, "Only on new tabs", .string("newtab")), (nil, "Never", .string("never"))], "Also in Firefox's View menu, under Toolbars."),
        toggle(.config, nil, "Warn before opening about:config", "browser.aboutConfig.showWarning"),
        toggle(.config, nil, "Offer to refresh Firefox after a long break", "browser.disableResetPrompt", on: .bool(false), off: .bool(true)),
        toggle(.config, nil, "Load userChrome.css and userContent.css", "toolkit.legacyUserProfileCustomizations.stylesheets", "Your own styling for Firefox's windows and pages."),
        value(.config, nil, "Tools in the sidebar", "sidebar.main.tools", "The buttons in Firefox's sidebar, separated by commas."),
        toggle(.config, nil, "Akamai firewall telemetry", "network.http.akamai_waf_telemetry.enabled", "Counts how often Akamai's firewall blocks a page."),
    ]

    // MARK: Settings with more to them

    private static var httpsOnly: Item {
        let all = "dom.security.https_only_mode", inPrivate = "dom.security.https_only_mode_pbm"
        // Firefox repeats the setting's name in every option, which is too long for a menu.
        func option(_ name: String, _ id: String, _ firefoxs: String, _ values: [String: PrefValue?]) -> Option {
            Option(name: Name(fallback: name), values: values, inFirefox: InFirefox(name: Name(id: id, fallback: firefoxs)))
        }
        return Item(page: .privacy, name: Name(id: "httpsonly-group", fallback: "HTTPS-Only Mode"), detailID: "httpsonly-group", detail: nil, prefs: [all, inPrivate], kind: .choice,
                    options: [option("In all windows", "httpsonly-radio-enabled", "Enable HTTPS-Only Mode in all windows", [all: .bool(true), inPrivate: nil]),
                              option("In private windows only", "httpsonly-radio-enabled-pbm", "Enable HTTPS-Only Mode in private windows only", [all: .bool(false), inPrivate: .bool(true)]),
                              option("Off", "httpsonly-radio-disabled3", "Don’t enable HTTPS-Only Mode", [all: .bool(false), inPrivate: .bool(false)])], covers: ["httpsonly-label2"])
    }

    /// Firefox calls two different levels "Custom", which says nothing about either.
    private static var encryptedDNS: Item {
        var i = choice(.privacy, "dns-over-https-group2", "DNS over HTTPS", "network.trr.mode",
                       [("preferences-doh-radio-default", "Default", .int(0)), (nil, "Encrypted when possible", .int(2)), (nil, "Always encrypted", .int(3)), ("preferences-doh-radio-off", "Off", .int(5))])
        for (n, warns) in [(1, false), (2, true)] {
            i.options[n].inFirefox = InFirefox(name: Name(id: "preferences-doh-radio-custom", fallback: "Custom"),
                                               box: Name(id: "preferences-doh-fallback-label", fallback: "Always warn me if secure DNS isn’t available"), isTicked: warns)
        }
        i.covers = ["preferences-doh-radio-group", "preferences-doh-fallback-label"]
        return i
    }

    // MARK: AI

    /// Firefox keeps the choice in one setting and what it means in others, and only its settings page brings the two together.
    private static let aiItems: [Item] = {
        func control(_ name: String) -> String { "browser.ai.control." + name }
        func item(_ id: String, _ name: String, _ prefs: [String], _ options: [(String, String, [PrefValue?])], covers: [String] = []) -> Item {
            Item(page: .ai, name: Name(id: id, fallback: name), detailID: id, detail: nil, prefs: prefs, kind: .choice,
                 options: options.map { Option(name: Name(id: $0.0.isEmpty ? nil : $0.0, fallback: $0.1), values: Dictionary(uniqueKeysWithValues: zip(prefs, $0.2))) }, covers: covers)
        }
        let available = ("preferences-ai-controls-state-available", "Available"), enabled = ("preferences-ai-controls-state-enabled", "Enabled"), blocked = ("preferences-ai-controls-state-blocked", "Blocked")
        let features = [
            item("preferences-ai-controls-translations-control", "Translations", [control("translations"), "browser.translations.enable"],
                 [(available.0, available.1, [nil, .bool(true)]), (blocked.0, blocked.1, [.string("blocked"), .bool(false)])]),
            item("preferences-ai-controls-speech-recognition-control", "Speech recognition", [control("speechRecognition")], [(available.0, available.1, [nil]), (blocked.0, blocked.1, [.string("blocked")])]),
            item("preferences-ai-controls-pdfjs-control", "Image alt text in Firefox PDF viewer", [control("pdfjsAltText"), "pdfjs.enableAltText", "pdfjs.enableGuessAltText", "pdfjs.enableAltTextModelDownload"],
                 [(available.0, available.1, [nil, .bool(true), .bool(false), .bool(false)]), (enabled.0, enabled.1, [.string("enabled"), .bool(true), .bool(true), .bool(true)]),
                  (blocked.0, blocked.1, [.string("blocked"), .bool(false), .bool(false), .bool(false)])]),
            item("preferences-ai-controls-tab-group-suggestions-control", "Tab group suggestions", [control("smartTabGroups"), "browser.tabs.groups.smart.enabled", "browser.tabs.groups.smart.optin"],
                 [(available.0, available.1, [nil, .bool(true), .bool(false)]), (enabled.0, enabled.1, [.string("enabled"), .bool(true), .bool(true)]), (blocked.0, blocked.1, [.string("blocked"), .bool(false), .bool(false)])]),
            item("preferences-ai-controls-sidebar-chatbot-control", "Chatbot in sidebar", [control("sidebarChatbot"), "browser.ml.chat.enabled", "browser.ml.chat.page", "browser.ml.chat.provider"],
                 [(available.0, available.1, [nil, .bool(true), .bool(true), .string("")])]
                    + [("Claude", "https://claude.ai/new"), ("ChatGPT", "https://chatgpt.com"), ("Google Gemini", "https://gemini.google.com"), ("HuggingChat", "https://huggingface.co/chat"), ("Le Chat Mistral", "https://chat.mistral.ai/chat")]
                    .map { ("", $0.0, [.string("enabled"), .bool(true), .bool(true), .string($0.1)]) }
                    + [(blocked.0, blocked.1, [.string("blocked"), .bool(false), .bool(false), .string("")])]),
            item("smart-window-select-label", "Smart Window", [control("smartWindow")], [(available.0, available.1, [nil]), (blocked.0, blocked.1, [.string("blocked")])]),
            item("preferences-ai-controls-custom-widgets-control", "Custom widgets", [control("generatedWidgets")],
                 [(available.0, available.1, [nil]), (enabled.0, enabled.1, [.string("enabled")]), (blocked.0, blocked.1, [.string("blocked")])]),
        ]
        // Firefox's big switch also moves every feature, and so does this one.
        var all = many(.ai, "preferences-ai-controls-block-ai", "Block AI enhancements",
                       on: [control("default"): .string("blocked"), "extensions.ml.enabled": .bool(false)], off: [control("default"): .string("available"), "extensions.ml.enabled": .bool(true)],
                       prefs: [control("default"), "extensions.ml.enabled"], "Blocks every AI feature Firefox has, and new ones it adds.")
        all.options[1].also = features.reduce(into: ["browser.ml.linkPreview.optin": .bool(false), "browser.tabs.groups.smart.userEnabled": .bool(false)]) { $0.merge($1.options.last!.values) { $1 } }
        all.options[0].also = all.options[1].also.mapValues { _ in nil }
        return [all] + features + [
            toggle(.ai, "ai-window-is-default-window", "Use Smart Window by default", "browser.smartwindow.isDefaultWindow", notYet),
            toggle(.ai, "ai-window-open-sidebar", "Open assistant automatically", "browser.smartwindow.sidebar.openByDefault", in: "Smart Window", notYet),
            toggle(.ai, "ai-window-smart-cursor-in-smart-window", "Show shortcuts when selecting text", "browser.ml.chat.shortcuts.smartwindow", in: "Smart Window", notYet),
            toggle(.ai, "ai-window-learn-from-chat-activity", "Learn from chats in Smart Window", "browser.smartwindow.memories.generateFromConversation", notYet),
            toggle(.ai, nil, "Learn from browsing in Classic and Smart Windows", "browser.smartwindow.memories.generateFromHistory", notYet, covers: ["ai-window-learn-from-browsing-activity"]),
        ]
    }()
}

// MARK: What isn't here

extension Catalog {
    /// Something on Firefox's settings pages that Foxkeeper doesn't offer. Search finds it and says why.
    public struct LeftOut: Equatable, Sendable, Identifiable {
        public var id: String { name.fallback }
        public var name: Name
        public var reason: String
        /// Firefox's label ids, control ids and about:config names that this explains.
        var covers: [String]
        public func matches(_ search: Search, _ l: FirefoxLabels) -> Bool {
            ([name.text(l)] + covers + covers.compactMap { l.texts[$0]?.label }).contains(where: search.matches)
        }
    }

    private static func out(_ id: String?, _ name: String, _ covers: [String], _ reason: String) -> LeftOut { LeftOut(name: Name(id: id, fallback: name), reason: reason, covers: covers + (id.map { [$0] } ?? [])) }
    private static let inAnotherFile = "Firefox keeps this in a separate file in each profile, not in its settings."

    public static let leftOut: [LeftOut] = [
        // Tied to one profile, one Mac or one account.
        out("download-save-where-3", "Save files to", ["browser.download.dir", "browser.download.folderList"], "A folder on this Mac, which each profile may want to be different."),
        out("windows-launch-on-login", "Open Firefox automatically when your computer starts up", ["windowsLaunchOnLogin"], "macOS keeps this, not Firefox."),
        out(nil, "Firefox's icon", ["browser.shell.customIcon.id"], "Firefox has to change its icon itself, so setting this from outside does nothing."),
        out(nil, "What to sync", ["services.sync.engine.*"], "It belongs to your Mozilla account, and Firefox already shares it between your devices."),
        out("browser-language-preferred-label", "Preferred language", ["browser-language-fallback-label"], "Each profile has to download the language first."),
        out("forms-os-reauth-2", "Require device sign in to manage passwords", ["signon.management.page.os-auth.locked.enabled", "autofill-payment-methods-require-device-sign-in-checkbox", "extensions.formautofill.creditCards.os-auth.locked.enabled"],
            "Firefox locks this on purpose. You can only change it in each profile's own settings, where it asks for your Mac password. The same goes for payment info."),
        // Not in Firefox's settings at all.
        out("search-default-engine", "Default search engine", ["search-separate-default-engine-dropdown", "search-enable-engine"], inAnotherFile),
        out("preferences-default-zoom-select", "Default zoom", [], inAnotherFile),
        out(nil, "What to do with each type of file", ["applications-filter"], inAnotherFile),
        out(nil, "Your list of containers", [], inAnotherFile + " Whether to use containers can be shared."),
        out(nil, "Websites you allowed, blocked or made an exception for", [], inAnotherFile + " What Firefox does with other websites can be shared."),
        out("permissions-notification-pause", "Pause notifications until Firefox restarts", [], "Firefox forgets it when it closes."),
        out(nil, "Fonts for other alphabets", ["font.language.group"], "Every alphabet has its own. Search for “font.name” to set one."),
        // The same thing by another name.
        out("sitedata-delete-on-close2", "Clear cookies and site data every time you close Firefox", [], "It's a shortcut for “Clear history when Firefox closes” and the settings under it."),
        out("history-mode-radio-group", "History", [], "It's a shortcut for “Always use private browsing mode” and the history settings."),
        out(nil, "Block trackers and suspected fingerprinters in all windows", ["preferences-etp-custom-tracking-protection-enabled-context", "preferences-etp-custom-suspect-fingerprinting-protection-enabled-context"],
            "Enhanced Tracking Protection does this when it's Strict."),
        out("preferences-ai-controls-key-points-control", "Key points in link previews", ["browser.ai.control.linkPreviewKeyPoints"], "It's the same as “Allow AI to read the beginning of the page and generate key points”."),
        // Off already.
        out(nil, "What Firefox sends to Mozilla", ["data-collection-health-report", "data-collection-usage-ping", "data-collection-run-studies", "data-collection-backlogged-crash-reports", "nimbus-rollouts"],
            "Always off, in every profile. See Telemetry."),
        out("addon-recommendations3", "Allow personalized extension recommendations", ["browser.discovery.enabled"], "It needs telemetry, which Foxkeeper keeps off."),
        // Not for sharing.
        out(nil, "Copy a profile", ["copyProfileSelect"], "It's an action, not a setting."),
        out(nil, "Downloaded translation languages", ["translationsDownloadLanguagesSelect"], inAnotherFile),
        out(nil, "Smart Window's AI model", ["smart-window-model-radio-group", "smart-window-model-custom-name", "smart-window-model-custom-url", "smart-window-model-custom-token", "browser.smartwindow.*"], "It may include a private key, which doesn't belong in a settings file."),
        out(nil, "Primary password and certificates", ["security.default_personal_cert"], "These protect a profile's own passwords, so each profile keeps its own."),
        // Not on a Mac.
        out(nil, "Settings for Windows and Linux", ["show-tabs-in-taskbar", "browser.taskbar.previews.enable", "browsing-use-onscreen-keyboard", "ui.osk.enabled", "browsing-gtk-use-non-overlay-scrollbars", "widget.gtk.overlay-scrollbars.enabled",
                                                    "forms-windows-sso", "network.http.windows-sso.enabled", "appearance-window-density-auto-touch-mode", "browser.touchmode.auto", "browser.startup.windowsLaunchOnLogin.enabled",
                                                    "update-application-background-enabled", "update-application-suppress-prompts-2", "app.update.suppressPrompts"], "They do nothing on a Mac."),
    ]

    /// Names in the code of Firefox's settings pages that aren't settings: dismissed messages, buttons that administrators can
    /// disable, switches Mozilla uses to roll features out, and older settings Firefox no longer uses.
    static let notSettings = [
        "pref.*", "security.disable_button.*", "app.update.disable_button.*", "browser.preferences.*", "browser.settings-redesign.enabled", "*.featureGate", "browser.ipProtection.*", "privacy.ui.*",
        "services.sync.cwtsMigrationNotification.dismissed", "browser.download.enableDeletePrivate", "browser.dataFeatureRecommendations.enabled", "browser.urlbar.quickactions.showPrefs", "browser.urlbar.quicksuggest.enabled",
        "browser.urlbar.quicksuggest.settingsUi", "browser.urlbar.scotchBonnet.enableOverride", "browser.search.update", "browser.tabs.groups.enabled", "browser.tabs.hoverPreview.enabled", "privacy.userContext.ui.enabled",
        "intl.multilingual.*", "media.setsinkid.enabled", "network.lna.blocking", "browser.contentblocking.features.strict", "urlclassifier.trackingTable",
        // How Firefox shows a setting that is in the list.
        "network.trr.custom_uri", "network.trr.default_provider_uri", "network.trr_ui.fallback_was_checked", "doh-rollout.disable-heuristics", "network.proxy.backup.*", "privacy.history.custom",
        // Replaced by newer ones, or only watched so the page can warn about them.
        "privacy.clearOnShutdown.*", "dom.ipc.processCount*", "accessibility.blockautorefresh", "privacy.donottrackheader.enabled", "network.cookie.blockFutureCookies", "privacy.firstparty.isolate", "privacy.resistFingerprinting*",
        "privacy.spoof_english", "privacy.socialtracking.block_cookies.enabled", "dom.security.https_first*", "network.dns.echconfig.enabled", "network.dns.http3_echconfig.enabled",
    ]

    /// Whether we know this name from Firefox's settings pages: as a setting, as left out, or as not a setting.
    static func explains(_ name: String) -> Bool {
        items.contains { $0.prefs.contains(name) || $0.covers.contains(name) || $0.name.id == name || $0.options.contains { $0.name.id == name } }
            || KnownPrefs.telemetryOff[name] != nil || isLeftOut(name) || notSettings.contains { fits(name, $0) }
    }
    static func isLeftOut(_ name: String) -> Bool { leftOut.contains { $0.covers.contains { fits(name, $0) } } }
    private static func fits(_ name: String, _ pattern: String) -> Bool {
        if pattern.hasPrefix("*") { return name.hasSuffix(pattern.dropFirst()) }
        return pattern.hasSuffix("*") ? name.hasPrefix(pattern.dropLast()) : name == pattern
    }
}
