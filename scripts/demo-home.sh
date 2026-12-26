#!/usr/bin/env bash
# Creates made-up Firefox profiles in the given folder, to try the app without touching real ones.
set -euo pipefail
D="${1:?usage: demo-home.sh <new folder>}"
[ ! -e "$D" ] || { echo "error: $D already exists" >&2; exit 1; }
F="$D/Library/Application Support/Firefox"
mkdir -p "$F/Profiles/aa.home" "$F/Profiles/bb.work" "$F/Profiles/cc.lab" "$F/Profile Groups" "$D/.config/foxkeeper/profiles"
sqlite3 "$F/Profile Groups/demo.sqlite" "CREATE TABLE Profiles(id INTEGER PRIMARY KEY,path TEXT,name TEXT,avatar TEXT,themeId TEXT,themeFg TEXT,themeBg TEXT);
CREATE TABLE SharedPrefs(id INTEGER PRIMARY KEY,name TEXT,value BLOB,isBoolean INTEGER);
INSERT INTO Profiles(path,name,avatar,themeBg) VALUES('Profiles/aa.home','Home','star','#7b5cff'),('Profiles/bb.work','Work','briefcase','#e8590c'),('Profiles/cc.lab','Lab','flask','#2b8a3e');
INSERT INTO SharedPrefs(name,value,isBoolean) VALUES('datareporting.healthreport.uploadEnabled',0,1),('app.shield.optoutstudies.enabled',1,1),('datareporting.usage.uploadEnabled',1,1);"
printf '[Profile0]\nName=x\nIsRelative=1\nPath=Profiles/bb.work\nStoreID=demo\n' > "$F/profiles.ini"
cat > "$F/Profiles/aa.home/prefs.js" <<'PREFS'
user_pref("browser.region.update.updated", 1766450000);
user_pref("browser.safebrowsing.malware.enabled", false);
user_pref("browser.safebrowsing.phishing.enabled", false);
user_pref("browser.uidensity", 1);
user_pref("browser.urlbar.trimURLs", false);
user_pref("network.trr.mode", 3);
user_pref("browser.contentblocking.category", "strict");
user_pref("browser.ctrlTab.sortByRecentlyUsed", true);
user_pref("browser.startup.page", 3);
user_pref("dom.security.https_only_mode", true);
user_pref("privacy.annotate_channels.strict_list.enabled", true);
user_pref("privacy.bounceTrackingProtection.mode", 1);
user_pref("privacy.fingerprintingProtection", true);
user_pref("privacy.query_stripping.enabled", true);
user_pref("privacy.query_stripping.enabled.pbmode", true);
user_pref("privacy.trackingprotection.consentmanager.skip.pbmode.enabled", false);
user_pref("privacy.trackingprotection.emailtracking.enabled", true);
user_pref("privacy.trackingprotection.enabled", true);
user_pref("privacy.trackingprotection.socialtracking.enabled", true);
user_pref("network.http.referer.disallowCrossSiteRelaxingDefault.top_navigation", true);
user_pref("layout.css.prefers-color-scheme.content-override", 0);
user_pref("browser.translations.neverTranslateLanguages", "de,fr");
user_pref("some.setting.foxkeeper.does.not.know", true);
user_pref("sidebar.verticalTabs", true);
user_pref("signon.rememberSignons", false);
PREFS
echo '{"key_privatebrowsing":{"modifiers":"accel,shift","key":"N"},"toggleSidebarKb":{"modifiers":"control","key":"S"},"manBookmarkKb":{}}' > "$F/Profiles/aa.home/customKeys.json"
echo 'user_pref("browser.uidensity", 2);' > "$F/Profiles/bb.work/prefs.js"
: > "$F/Profiles/cc.lab/prefs.js"
mkdir "$F/Profiles/aa.home/chrome" "$F/Profiles/bb.work/chrome"
echo '#nav-bar { background: #243047 !important; }' > "$F/Profiles/aa.home/chrome/userChrome.css"
echo '@-moz-document url("about:newtab") { body { background: #243047 !important; } }' > "$F/Profiles/bb.work/chrome/userContent.css"
