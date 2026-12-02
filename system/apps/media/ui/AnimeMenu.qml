pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import "MediaGridPaging.js" as MediaGridPaging
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Wayland._BackgroundEffect
import qs.modules.components
import qs.modules.theme
import qs.modules.services
import qs.modules.globals
import qs.modules.widgets.dashboard.controls

PanelWindow {
    id: root

    readonly property bool orbital: Styling.shellStyle === "orbital"
    property bool opened: false
    property bool backendStarted: false
    property bool ready: false
    property bool loading: false
    property bool detailLoading: false
    property bool hasMore: true
    property int emptyCataloguePages: 0
    property bool loadFailed: false
    property int requestId: 0
    property int detailRequest: 0
    property int cataloguePage: 1
    property string mediaKind: "anime"
    readonly property bool isYoutube: mediaKind === "youtube"
    readonly property string mediaName: ({anime: "Anime", movies: "Movies", tv: "TV", youtube: "YouTube"})[mediaKind]
    property var tabStates: ({})
    property string pageView: "browse"
    property string previousPage: "browse"
    property string settingsSection: "general"
    property string query: ""
    property string category: "most-popular"
    property string message: "Choose a show to see its details"
    property string playback: ""
    property bool downloadActive: false
    property string downloadStatus: ""
    property string beforeDownloads: "browse"
    property var savedDownloads: ({folder: "", files: []})
    property int downloadsRequest: 0
    property bool downloadsBusy: false
    property string downloadsError: ""
    property bool trashDownloadBusy: false
    onOpenedChanged: if (!opened) trashDownloadPrompt.close()
    property bool playbackPaused: false
    property bool seekAvailable: false
    property bool introAvailable: false
    property string seekTargetText: ""
    property bool nextEpisodeAvailable: false
    property string nextEpisodeLabel: "Next episode"
    property string nextEpisodeTitle: ""
    property bool nextEpisodeResumesPlayback: false
    property string playbackShowId: ""
    property string playbackEpisodeToken: ""
    property string playbackWindowTitle: ""
    readonly property bool playerWindowPresent: NiriService.clients.values.some(value => /^(vlc|org\.videolan\.vlc|mpv)$/i.test(value.appId))
    readonly property var playbackClient: NiriService.focusedClient
        ?? NiriService.clients.values.find(value => value.id === NiriService.focusedWorkspace?.activeWindowId) ?? null
    readonly property bool playbackWindowFocused: /^(vlc|org\.videolan\.vlc|mpv)$/i.test(playbackClient?.appId ?? "")
        && ((playbackWindowTitle.length > 0 && (playbackClient?.title ?? "").startsWith(playbackWindowTitle))
            || (nextEpisodeAvailable && /Media Browser EOF/.test(playbackClient?.title ?? "")))
    readonly property bool nextOverlayVisible: ready && nextEpisodeAvailable && playbackWindowFocused
        && !opened && !GlobalStates.lockscreenVisible && !NiriService.overviewOpen
    readonly property bool seekOverlayVisible: ready && seekAvailable && playbackWindowFocused
        && !opened && !GlobalStates.lockscreenVisible && !NiriService.overviewOpen
    readonly property bool introOverlayVisible: ready && introAvailable && playbackWindowFocused
        && !opened && !GlobalStates.lockscreenVisible && !NiriService.overviewOpen
    onPlayerWindowPresentChanged: { if (playerWindowPresent) backendStarted = true; }
    Component.onCompleted: { if (playerWindowPresent) backendStarted = true; }
    property string captionStatus: ""
    property bool subtitlesOff: true
    property bool whisperSelected: false
    property var subtitleTracks: ({selected: "off", options: [{id: "off", label: "Off"}], available: false})
    readonly property bool captionsEnabled: (settings.live_subtitles ?? true) && whisperSelected && !subtitlesOff
    property var selectedShow: ({})
    property var details: ({})
    property var settings: ({})
    property var confirmedSettings: ({})
    property var pendingSettings: ({})
    property var inFlightSettings: ({})
    property int settingsSequence: 0
    property int settingsInFlight: 0
    property string settingsError: ""
    property var torbox: ({connected: false, text: "TorBox is not connected."})
    property bool torboxBusy: false
    property bool torboxManual: false
    property var youtubeRecommendations: []
    property var youtubeAccount: ({connected: false, browsers: [], text: "Connect your YouTube account for a personalized For You page."})
    property bool youtubeBusy: false
    property list<string> mediaGenres: []
    property var filterOptions: []
    property var appliedFilters: ({})
    property var draftFilters: ({})
    readonly property int filterCount: Object.values(appliedFilters).filter(value => value !== "").length
    property list<string> episodes: []
    property int selectedEpisode: 0
    readonly property real unit: Styling.fontSize(0)
    property string screenName: ""

    screen: Quickshell.screens.find(s => s.name === root.screenName) ?? Quickshell.screens[0]
    readonly property bool active: opened && !GlobalStates.lockscreenVisible
    readonly property bool presented: active
    // Release the browser and its transport when neither browsing nor playing.
    // A short grace period lets an in-flight player launch create its window.
    Timer {
        interval: 3000
        running: !root.opened && !root.playerWindowPresent
        onTriggered: Qt.quit()
    }
    visible: presented && !GlobalStates.lockscreenVisible
    mask: Region {
        item: root.presented && !GlobalStates.lockscreenVisible ? inputArea : null
    }
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "rebos_shell-anime"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    // Do not request background blur: an empty/off-screen blur region
    // is treated as full-surface by the compositor.

    function toggle(): void {
        if (opened) { opened = false; return; }
        screenName = NiriService.focusedMonitor?.name ?? Quickshell.screens[0]?.name ?? "";
        opened = true;
        backendStarted = true;
        if (ready && shows.count === 0 && !loading) load(false);
        if (pageView === "downloads") refreshDownloads();
        Qt.callLater(() => pageView === "browse" ? search.focusInput() : card.forceActiveFocus());
    }
    function back(): void {
        if (pageView === "settings") pageView = previousPage;
        else if (pageView === "downloads") pageView = beforeDownloads;
        else if (pageView === "filters") pageView = "browse";
        else if (pageView === "details") pageView = "browse";
        else opened = false;
        if (pageView === "browse" && opened) Qt.callLater(() => search.focusInput());
    }
    function send(data): void {
        if (ready) backend.write(JSON.stringify(data) + "\n");
    }
    function startDownload(data): void {
        downloadActive = true;
        downloadStatus = "Preparing download…";
        send(data);
    }
    function openDownloads(): void {
        beforeDownloads = pageView;
        pageView = "downloads";
        downloadsList.forceActiveFocus();
        refreshDownloads();
    }
    function refreshDownloads(): void {
        if (!ready) return;
        downloadsBusy = true;
        downloadsError = "";
        downloadsRequest++;
        send({action: "downloads", request: downloadsRequest});
    }
    function openDownloadUrl(url: string): void {
        if (Qt.openUrlExternally(url)) opened = false;
        else downloadsError = "Could not open this item.";
    }
    function seekTime(seconds: real): string {
        const time = Math.floor(seconds);
        const hours = Math.floor(time / 3600);
        const minutes = Math.floor(time / 60) % 60;
        const remainder = (time % 60).toString().padStart(2, "0");
        return hours ? hours + ":" + minutes.toString().padStart(2, "0") + ":" + remainder : minutes + ":" + remainder;
    }
    function switchMedia(kind: string): void {
        if (mediaKind === kind) return;
        const items = [];
        for (let i = 0; i < shows.count; i++) items.push(Object.assign({}, shows.get(i)));
        tabStates[mediaKind] = {items: items, query: query, category: category, filters: appliedFilters,
            page: cataloguePage, hasMore: hasMore, emptyPages: emptyCataloguePages, message: message, scroll: grid.contentY,
            needsLoad: loading || loadFailed, pendingAppend: loading && cataloguePage > 1};
        requestId++;
        detailRequest++;
        mediaKind = kind;
        pageView = "browse";
        loading = false;
        detailLoading = false;
        loadFailed = false;
        details = ({});
        episodes = [];
        selectedShow = ({});
        const state = tabStates[kind];
        query = state?.query ?? "";
        search.text = query;
        category = state?.category ?? (kind === "youtube" ? "for-you" : "most-popular");
        appliedFilters = state?.filters ?? ({});
        draftFilters = Object.assign({}, appliedFilters);
        cataloguePage = state?.page ?? 1;
        hasMore = state?.hasMore ?? true;
        emptyCataloguePages = state?.emptyPages ?? 0;
        shows.clear();
        if (state) {
            for (const item of state.items) shows.append(item);
            message = state.message;
            if (state.needsLoad && !state.items.length) load(false);
            else {
                if (state.pendingAppend) cataloguePage--;
                if (state.needsLoad) load(true);
                Qt.callLater(() => { grid.contentY = state.scroll; });
            }
        } else load(false);
        categoryPicker.currentIndex = Math.max(0, (mediaKind === "anime" ? ["most-popular", "recently-updated", "top-rated", "history"] : mediaKind === "youtube" ? ["for-you", "history"] : ["most-popular", "featured", "recently-updated", "history"]).indexOf(category));
        Qt.callLater(() => search.focusInput());
    }
    function chooseRecommendation(value: string): void {
        category = value;
        query = "";
        search.text = "";
        categoryPicker.currentIndex = Math.max(0, ["for-you", "history"].indexOf(value));
        load(false);
    }
    function browseCredit(prefix: string, value: string): void {
        pageView = "browse";
        query = prefix + ": " + value;
        search.text = query;
        load(false);
        Qt.callLater(() => search.focusInput());
    }
    function episodeLabel(value: string): string {
        return details.episodeLabels?.[value] ?? (mediaKind === "movies" ? "Movie" : mediaKind === "youtube" ? "Video" : "Episode " + value);
    }
    function chooseSeason(index: int): void {
        const season = details.seasons?.[index];
        if (!season || season.id === details.seasonId) return;
        detailRequest++;
        detailLoading = true;
        episodes = [];
        send({action: "season", request: detailRequest, show: selectedShow, seasonId: season.id});
    }
    function load(append) {
        if (!ready || (append && (loading || !hasMore))) return;
        requestId++;
        if (!append) { cataloguePage = 1; shows.clear(); hasMore = true; emptyCataloguePages = 0; }
        else cataloguePage++;
        loading = true;
        loadFailed = false;
        message = "Loading " + mediaName.toLowerCase() + "…";
        send({action: "catalogue", request: requestId, kind: mediaKind, category: category, query: query, page: cataloguePage, filters: appliedFilters});
    }
    function openFilters(): void {
        if (mediaKind !== "anime") return;
        draftFilters = Object.assign({}, appliedFilters);
        pageView = "filters";
        card.forceActiveFocus();
    }
    function setDraftFilter(key: string, value: string): void {
        const updated = Object.assign({}, draftFilters);
        updated[key] = value;
        draftFilters = updated;
    }
    function applyFilters(): void {
        if (draftFilters.sy && draftFilters.ey && Number(draftFilters.sy) > Number(draftFilters.ey)) return;
        appliedFilters = Object.assign({}, draftFilters);
        if (category === "history") { category = "most-popular"; categoryPicker.currentIndex = 0; }
        query = search.text.trim();
        pageView = "browse";
        load(false);
        Qt.callLater(() => search.focusInput());
    }
    function loadNearBottom(): void {
        if (!active || !ready || pageView !== "browse" || loading || loadFailed || !hasMore || emptyCataloguePages >= 3) return;
        const ahead = mediaKind === "movies" || mediaKind === "tv" ? grid.height * 2 : unit * 12;
        if (MediaGridPaging.needsMore(shows.count, grid.width, grid.height, grid.cellWidth, grid.cellHeight,
                grid.contentY - grid.originY, grid.contentHeight, ahead)) load(true);
    }
    function selectShow(show): void {
        selectedShow = Object.assign({}, show, {kind: mediaKind});
        details = ({});
        episodes = [];
        selectedEpisode = 0;
        pageView = "details";
        detailLoading = true;
        detailRequest++;
        send({action: "details", request: detailRequest, show: selectedShow});
        Qt.callLater(() => { if (detailScroll.contentItem) detailScroll.contentItem.contentY = 0; });
        card.forceActiveFocus();
    }
    function youtubeQueue(): var {
        if (!isYoutube) return [];
        const items = [];
        for (let i = 0; i < shows.count; i++) {
            const row = shows.get(i);
            if (row.url) items.push({url: row.url, title: row.title});
        }
        return items;
    }
    function playCard(index: int): void {
        if (!ready || index < 0 || index >= shows.count) return;
        grid.currentIndex = index;
        send({action: "quick_play", queue: youtubeQueue(), show: Object.assign({}, shows.get(index), {kind: mediaKind})});
    }
    function updateSetting(key: string, value): void {
        if (!ready) {
            settings = Object.assign({}, confirmedSettings);
            settingsError = "Reconnect to the playback service before changing settings.";
            return;
        }
        pendingSettings = Object.assign({}, pendingSettings, {[key]: value});
        settings = Object.assign({}, confirmedSettings, inFlightSettings, pendingSettings);
        settingsError = "";
        sendPendingSettings();
    }
    function sendPendingSettings(): void {
        if (!ready || settingsInFlight || Object.keys(pendingSettings).length === 0) return;
        inFlightSettings = pendingSettings;
        pendingSettings = ({});
        settingsInFlight = ++settingsSequence;
        send({action: "settings", request: settingsInFlight, settings: inFlightSettings});
    }
    function settleSettings(data, failed: bool): void {
        if (settingsInFlight && data.request !== settingsInFlight) return;
        if (!settingsInFlight && data.request) return;
        if (failed && !settingsInFlight) return;
        const canonical = failed ? data.settings : data.data;
        if (canonical && typeof canonical === "object" && !Array.isArray(canonical))
            confirmedSettings = Object.assign({}, canonical);
        settingsInFlight = 0;
        inFlightSettings = ({});
        settingsError = failed ? (data.text || "Could not save settings.") : "";
        settings = Object.assign({}, confirmedSettings, pendingSettings);
        sendPendingSettings();
    }
    function receive(line: string): void {
        let data;
        try { data = JSON.parse(line); } catch (_) { message = "Could not read the media service response"; return; }
        Qt.callLater(() => {
            if (data.event === "connection-lost") {
                if (settingsInFlight || Object.keys(pendingSettings).length)
                    settingsError = "Connection lost before settings were confirmed. Reconnect to check saved values.";
                settingsInFlight = 0;
                pendingSettings = ({});
                inFlightSettings = ({});
                settings = Object.assign({}, confirmedSettings);
                ready = false;
                downloadsBusy = false;
                trashDownloadBusy = false;
                nextEpisodeAvailable = false;
                nextEpisodeResumesPlayback = false;
                if (loading && cataloguePage > 1) cataloguePage--;
                loadFailed = loading;
                loading = false;
                detailLoading = false;
                torboxBusy = false;
                message = "Reconnecting to playback service…";
            } else if (data.event === "ready") {
                ready = true;
                trashDownloadBusy = false;
                if (downloadActive) downloadStatus = "The download was interrupted.";
                downloadActive = false;
                if (message === "Reconnecting to playback service…" || message.startsWith("Playback menu disconnected"))
                    message = shows.count > 0 ? shows.count + " results" : "Choose a show to see its details";
                confirmedSettings = Object.assign({}, data.settings);
                settings = Object.assign({}, confirmedSettings);
                settingsInFlight = 0;
                pendingSettings = ({});
                inFlightSettings = ({});
                settingsError = "";
                torbox = data.torbox ?? ({connected: false, text: "TorBox is not connected."});
                torboxBusy = false;
                filterOptions = data.filterOptions ?? [];
                mediaGenres = data.mediaGenres ?? [];
                youtubeRecommendations = data.youtubeRecommendations ?? [];
                youtubeAccount = data.youtubeAccount ?? youtubeAccount;
                youtubeBusy = false;
                if (opened && shows.count === 0) load(false);
                if (opened && pageView === "downloads") refreshDownloads();
            } else if (data.event === "catalogue" && data.request === requestId) {
                const existing = new Map();
                for (let i = 0; i < shows.count; i++) existing.set(shows.get(i).id, i);
                let added = 0;
                const items = Array.isArray(data.data) ? data.data : (data.data.items ?? []);
                for (const show of items) {
                    if (!existing.has(show.id)) {
                        existing.set(show.id, shows.count);
                        shows.append(Object.assign({kind: "anime", url: "", route: "", availabilityLabel: "Availability not confirmed", sourceAvailability: "unknown", seasonEntries: ""}, show));
                        added++;
                    } else if (show.seasonEntries) {
                        const index = existing.get(show.id);
                        const seasons = new Map();
                        for (const season of JSON.parse(shows.get(index).seasonEntries || "[]").concat(JSON.parse(show.seasonEntries)))
                            seasons.set(season.id, season);
                        shows.setProperty(index, "seasonEntries", JSON.stringify(Array.from(seasons.values())));
                    }
                }
                hasMore = !Array.isArray(data.data) ? data.data.hasMore : added > 0 && (category !== "history" || query.length > 0 || filterCount > 0);
                loading = false;
                emptyCataloguePages = added === 0 ? emptyCataloguePages + 1 : 0;
                fillGridTimer.restart();
                const countMessage = (isYoutube && !query && category !== "history" ? (youtubeRecommendations.find(row => row.id === category)?.title ?? "Popular") + " recommendations · " : filterCount > 0 ? "Filtered · " : "") + shows.count + (hasMore ? " results · Scroll for more" : " results · End of results");
                message = (mediaKind === "movies" || mediaKind === "tv" ? "English audio · No CAM · HTTPS only · " : "") + countMessage;
                if (grid.currentIndex < 0 && shows.count) grid.currentIndex = 0;
            } else if (data.event === "availability") {
                for (const show of data.data) {
                    for (let i = 0; i < shows.count; i++) {
                        if (shows.get(i).id === show.id) {
                            shows.setProperty(i, "availabilityLabel", show.availabilityLabel);
                            shows.setProperty(i, "sourceAvailability", show.sourceAvailability);
                            break;
                        }
                    }
                    for (const kind of ["movies", "tv"]) {
                        const state = tabStates[kind];
                        if (state) for (const item of state.items) {
                            if (item.id === show.id) Object.assign(item, {availabilityLabel: show.availabilityLabel, sourceAvailability: show.sourceAvailability});
                        }
                    }
                    if (selectedShow.id === show.id) selectedShow = Object.assign({}, selectedShow, {availabilityLabel: show.availabilityLabel, sourceAvailability: show.sourceAvailability});
                }
            } else if (data.event === "details" && data.request === detailRequest) {
                details = data.data;
                selectedShow = Object.assign({}, selectedShow, data.data.show ?? ({}), {episodeLabels: data.data.episodeLabels ?? ({})});
                episodes = data.data.episodes;
                selectedEpisode = playbackShowId === selectedShow.id && episodes.indexOf(playbackEpisodeToken) >= 0 ? episodes.indexOf(playbackEpisodeToken) : data.data.resumeIndex;
                detailLoading = false;
                if (pageView === "details") Qt.callLater(() => mediaKind === "movies" || (isYoutube && episodes.length <= 1) ? playSelection.forceActiveFocus() : episodeGrid.forceActiveFocus());
            } else if (data.event === "season" && data.request === detailRequest) {
                details = Object.assign({}, details, data.data);
                selectedShow = Object.assign({}, selectedShow, data.data.show ?? ({}), {episodeLabels: data.data.episodeLabels ?? ({})});
                episodes = data.data.episodes;
                selectedEpisode = playbackShowId === selectedShow.id && episodes.indexOf(playbackEpisodeToken) >= 0 ? episodes.indexOf(playbackEpisodeToken) : data.data.resumeIndex;
                detailLoading = false;
            } else if (["torbox", "torbox_connect", "torbox_check", "torbox_disconnect", "torbox_key"].indexOf(data.event) >= 0) {
                torbox = data.data;
                torboxBusy = false;
                if (data.event === "torbox_connect" && torbox.url) {
                    Qt.openUrlExternally(torbox.url);
                    opened = false;
                }
            } else if (["youtube_account", "youtube_connect", "youtube_disconnect"].indexOf(data.event) >= 0) {
                youtubeAccount = data.data;
                youtubeBusy = false;
                if (data.event !== "youtube_account") {
                    delete tabStates.youtube;
                    if (isYoutube) chooseRecommendation("for-you");
                }
            } else if (data.event === "settings") {
                settleSettings(data, false);
            } else if (data.event === "verification") {
                opened = false;
                playback = data.text;
            } else if (data.event === "download") {
                downloadActive = data.active;
                downloadStatus = data.text;
                if (opened && pageView === "downloads" && !data.active) refreshDownloads();
            } else if (data.event === "downloads" && data.request === downloadsRequest) {
                savedDownloads = data.data;
                downloadsBusy = false;
            } else if (data.event === "trash_download") {
                trashDownloadBusy = false;
                refreshDownloads();
            } else if (data.event === "playback") {
                playback = data.text;
                if (/^(Playing|Paused) · /.test(data.text)) playbackWindowTitle = data.text.replace(/^(Playing|Paused) · /, "");
            } else if (data.event === "next-episode") {
                nextEpisodeAvailable = data.available;
                nextEpisodeLabel = data.label ?? "Next episode";
                nextEpisodeTitle = data.target ?? "";
                nextEpisodeResumesPlayback = data.resumes ?? false;
            } else if (data.event === "paused") {
                playbackPaused = data.value;
            } else if (data.event === "skip-intro") {
                introAvailable = data.available;
            } else if (data.event === "seek-preview") {
                seekAvailable = data.available;
                seekTargetText = data.target == null ? "" : "Seeking to " + seekTime(data.target);
            } else if (data.event === "captions") {
                captionStatus = data.text;
            } else if (data.event === "subtitle-tracks") {
                subtitleTracks = {selected: data.selected, options: data.options ?? [], available: data.available ?? false, generating: data.generating ?? false, failed: data.failed ?? false};
            } else if (data.event === "subtitle-state") {
                subtitlesOff = data.off;
                whisperSelected = data.whisper ?? !data.off;
            } else if (data.event === "episode") {
                playbackShowId = data.show;
                playbackEpisodeToken = data.episode ?? "";
                if (data.show === selectedShow.id) {
                    if (!data.episode) selectedEpisode = data.index;
                    else if (episodes.indexOf(data.episode) >= 0) selectedEpisode = episodes.indexOf(data.episode);
                    else if (root.mediaKind === "tv" || root.mediaKind === "anime") {
                        const season = data.episode.split(":")[0];
                        const index = details.seasons?.findIndex(value => value.id === season) ?? -1;
                        if (index >= 0) chooseSeason(index);
                    }
                }
            } else if (data.event === "poster") {
                for (let i = 0; i < shows.count; i++) {
                    if (shows.get(i).id === data.data.id) shows.setProperty(i, "image", data.data.image);
                }
                if (selectedShow.id === data.data.id) selectedShow = Object.assign({}, selectedShow, {image: data.data.image});
            } else if (data.event === "error") {
                if (data.action === "trash_download") {
                    trashDownloadBusy = false;
                    downloadsError = data.text;
                } else if (data.action === "downloads") {
                    if (data.request === downloadsRequest) {
                        downloadsBusy = false;
                        downloadsError = data.text;
                    }
                } else if (data.action === "download" || data.action === "download_season") {
                    downloadActive = false;
                    downloadStatus = data.text;
                } else if (data.action === "settings") {
                    settleSettings(data, true);
                } else if (data.action === "catalogue" && data.request === requestId) {
                    loading = false; loadFailed = true;
                    if (cataloguePage > 1) cataloguePage--;
                    message = data.text;
                } else if ((data.action === "details" || data.action === "season") && data.request === detailRequest) {
                    detailLoading = false; details = Object.assign({}, details, {warning: data.text});
                } else if ((data.action ?? "").startsWith("youtube_")) {
                    youtubeBusy = false;
                    youtubeAccount = Object.assign({}, youtubeAccount, {text: data.text});
                } else if ((data.action ?? "").startsWith("torbox_")) {
                    torboxBusy = false;
                    torbox = Object.assign({}, torbox, {text: data.text});
                } else if (data.action !== "catalogue" && data.action !== "details" && data.action !== "season" && data.action !== "poster") playback = data.text;
            }
        });
    }

    IpcHandler {
        target: "anime"
        function toggle(): void { root.toggle(); }
        function close(): void { root.opened = false; }
        function back(): void { root.back(); }
        function select(index: int): void {
            if (index >= 0 && index < shows.count) root.selectShow(shows.get(index));
        }
        function quickPlay(index: int): void { root.playCard(index); }
        function scrollToEnd(): void { grid.positionViewAtEnd(); root.loadNearBottom(); }
        function media(kind: string): void { if (["anime", "movies", "tv", "youtube"].indexOf(kind) >= 0) root.switchMedia(kind); }
        function searchQuery(value: string): void { search.text = value; root.query = value.trim(); root.load(false); }
        function recommendation(value: string): void {
            if (root.isYoutube && root.youtubeRecommendations.some(row => row.id === value)) root.chooseRecommendation(value);
        }
        function season(index: int): void { root.chooseSeason(index); }
        function play(index: int): void {
            if (index >= 0 && index < root.episodes.length) root.send({action: "play", queue: root.youtubeQueue(), show: root.selectedShow, episodes: root.episodes, index: index});
        }
        function filters(): void { root.openFilters(); }
        function filter(key: string, value: string): void { root.setDraftFilter(key, value); }
        function applyFilters(): void { root.applyFilters(); }
        function settings(): void { root.previousPage = root.pageView; root.settingsSection = "general"; root.pageView = "settings"; card.forceActiveFocus(); }
        function status(): string {
            return JSON.stringify({open: root.opened, presented: root.presented,
                sheetY: card.y, sheetHeight: card.height, screenHeight: root.height,
                ready: root.ready, view: root.pageView, settingsSection: root.settingsSection, emptyCataloguePages: root.emptyCataloguePages, gridHeight: grid.height, gridColumns: Math.round(grid.width / grid.cellWidth),
                nextEpisodeAvailable: root.nextEpisodeAvailable, nextEpisodeLabel: root.nextEpisodeLabel, nextEpisodeTitle: root.nextEpisodeTitle,
                nextOverlayVisible: root.nextOverlayVisible, playbackWindowFocused: root.playbackWindowFocused,
                playbackWindowTitle: root.playbackWindowTitle, activeWindowTitle: root.playbackClient?.title ?? "",
                nextOverlayX: nextOverlay.cardX, nextOverlayY: nextOverlay.cardY,
                searchText: search.text, searchFocused: search.inputActiveFocus, cardFocused: card.activeFocus, kind: root.mediaKind, category: root.category, hasMore: root.hasMore, title: root.selectedShow.title ?? "", seasonCount: root.details.seasons?.length ?? 0, shows: shows.count, loading: root.loading, detailLoading: root.detailLoading,
                cast: root.details.cast ?? [], directors: root.details.directors ?? [], genres: root.details.genres ?? [], youtubeConnected: root.youtubeAccount.connected ?? false, youtubeAutoNext: root.settings.youtube_auto_next ?? true, youtubeBusy: root.youtubeBusy, recommendationGroups: root.youtubeRecommendations.length, episodes: root.episodes.length, metadata: root.details.metadata?.length ?? 0,
                descriptionLength: root.details.description?.length ?? 0, filters: root.appliedFilters,
                filterFields: root.filterOptions.length, page: root.cataloguePage, message: root.message,
                subtitleFont: root.settings.subtitle_font ?? "OpenDyslexic", liveSubtitles: root.settings.live_subtitles ?? true, captions: root.captionStatus,
                subtitleSource: root.subtitleTracks.selected, subtitleOptions: root.subtitleTracks.options, captionDelay: root.settings.caption_delay ?? 0, subtitlesOff: root.subtitlesOff, captionsEnabled: root.captionsEnabled});
        }
    }
    Process {
        id: backend
        command: ["python", "-u", Quickshell.env("REBOS_STREAMER_ROOT") + "/menu_client.py"]
        stdinEnabled: true
        running: root.backendStarted
        stdout: SplitParser { onRead: line => root.receive(line) }
        stderr: StdioCollector { onStreamFinished: { if (text.length) console.warn("Anime backend:", text); } }
        onExited: {
            root.ready = false;
            root.nextEpisodeAvailable = false;
            root.nextEpisodeResumesPlayback = false;
            root.seekAvailable = false;
            root.introAvailable = false;
            root.seekTargetText = "";
            root.backendStarted = false;
            root.loading = false;
            root.detailLoading = false;
            root.message = "Reconnecting to playback service…";
        }
    }
    Timer {
        interval: 1000
        running: (root.opened || root.playerWindowPresent) && !root.backendStarted
        onTriggered: root.backendStarted = true
    }
    PlaybackNextOverlay {
        id: nextOverlay
        offered: root.nextOverlayVisible
        introAvailable: root.introOverlayVisible
        seekAvailable: root.seekOverlayVisible
        seekTargetText: root.seekTargetText
        buttonLabel: root.nextEpisodeLabel
        destination: root.nextEpisodeTitle
        outputName: root.playbackClient?.monitor ?? ""
        playerPosition: root.playbackClient?.at ?? [0, 0]
        playerSize: root.playbackClient?.size ?? [0, 0]
        fullscreen: NiriService.fullscreenOutputs.includes(outputName)
        onActivated: root.send({action: "next_episode"})
        onSkipIntro: root.send({action: "skip_intro"})
    }
    ListModel { id: shows }
    onActiveChanged: fillGridTimer.restart()
    onPageViewChanged: fillGridTimer.restart()
    onReadyChanged: fillGridTimer.restart()
    Timer {
        id: fillGridTimer
        interval: 80
        onTriggered: root.loadNearBottom()
    }

    component MenuButton: Button {
        id: control
        property bool selected: false
        property bool glowing: false
        property bool navigationTab: false
        padding: root.unit * 0.75
        hoverEnabled: true
        opacity: enabled ? 1 : 0.45
        Keys.onReturnPressed: event => { if (enabled) clicked(); event.accepted = true; }
        Keys.onEnterPressed: event => { if (enabled) clicked(); event.accepted = true; }
        contentItem: StyledText {
            text: control.text
            color: root.orbital && control.navigationTab ? Colors.overBackground : control.selected ? Colors.overPrimary : Colors.overSurface
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        background: StyledRect {
            variant: control.selected && !(root.orbital && control.navigationTab) ? "primary" : control.hovered || control.activeFocus ? "focus" : "common"
            radius: Styling.radius(8)
            backgroundOpacity: root.orbital && control.navigationTab && !control.hovered && !control.activeFocus ? 0 : -1
            Rectangle {
                visible: root.orbital && control.navigationTab && control.selected
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width * 0.5
                height: 2
                color: Colors.primary
            }
            layer.enabled: control.glowing
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: Colors.primary
                shadowBlur: 0.65
                shadowOpacity: 0.65
                shadowHorizontalOffset: 0
                shadowVerticalOffset: 0
            }
        }
    }
    component MenuCombo: SettingsComboBox {}

    MouseArea { id: inputArea; anchors.fill: parent; enabled: root.active; onClicked: root.opened = false }
    StyledRect {
        id: card
        objectName: "media-content-sheet"
        visible: root.presented && !GlobalStates.lockscreenVisible
        variant: "popup"
        radius: Styling.radius(20)
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(root.width - root.unit * 2, root.unit * 110)
        height: Math.min(root.height - root.unit * 4, root.unit * 78)
        y: root.height - height - root.unit
        clip: true
        focus: true
        Keys.onEscapePressed: event => { root.back(); event.accepted = true; }
        MouseArea { anchors.fill: parent; onClicked: card.forceActiveFocus() }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: root.unit
            spacing: root.unit * 0.65
            StyledRect {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: root.unit * 3
                Layout.preferredHeight: root.unit * 0.25
                variant: "focus"
                radius: height / 2
            }
            RowLayout {
                Layout.fillWidth: true
                MenuButton { visible: root.pageView !== "browse"; text: "‹ Back"; onClicked: root.back() }
                StyledText {
                    Layout.fillWidth: true
                    text: root.pageView === "details" ? (root.selectedShow.title ?? root.mediaName)
                        : ({settings: "Media settings", filters: "Search filters", downloads: "Downloads"})[root.pageView] ?? "Media Browser"
                    font.family: Styling.displayFont
                    font.pixelSize: Styling.fontSize(6)
                    font.bold: true
                    elide: Text.ElideRight
                }
                BusyIndicator { running: root.loading || root.detailLoading; visible: running; implicitWidth: root.unit * 2; implicitHeight: implicitWidth }
                MenuButton {
                    text: "Downloads"
                    visible: root.pageView === "browse" || root.pageView === "details"
                    onClicked: root.openDownloads()
                }
                MenuButton {
                    text: "Settings"
                    visible: root.pageView !== "settings"
                    onClicked: { root.previousPage = root.pageView; root.settingsSection = "general"; root.pageView = "settings"; }
                }
                MenuButton { text: "×"; Accessible.name: "Close media menu"; onClicked: root.opened = false }
            }
            RowLayout {
                visible: root.pageView === "browse"
                Layout.fillWidth: true
                Repeater {
                    model: [{kind: "anime", title: "Anime"}, {kind: "movies", title: "Movies"}, {kind: "tv", title: "TV"}, {kind: "youtube", title: "YouTube"}]
                    delegate: MenuButton {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 0
                        text: modelData.title
                        navigationTab: true
                        selected: root.mediaKind === modelData.kind
                        onClicked: root.switchMedia(modelData.kind)
                    }
                }
            }
            ColumnLayout {
                visible: root.pageView === "browse"
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: root.unit
                RowLayout {
                    Layout.fillWidth: true
                    SearchInput {
                        id: search
                        Layout.fillWidth: true
                        placeholderText: root.isYoutube ? "Search YouTube or paste a link…" : "Search " + root.mediaName.toLowerCase() + "…"
                        clearOnEscape: false
                        onAccepted: { root.query = text.trim(); root.load(false); }
                        onEscapePressed: root.back()
                        onDownPressed: { grid.forceActiveFocus(); if (grid.currentIndex < 0 && shows.count) grid.currentIndex = 0; }
                    }
                    MenuCombo {
                        visible: root.mediaKind === "movies" || root.mediaKind === "tv"
                        model: ["Title", "Actor", "Genre"]
                        currentIndex: search.text.toLowerCase().startsWith("actor:") ? 1 : search.text.toLowerCase().startsWith("genre:") ? 2 : 0
                        onActivated: {
                            const value = search.text.replace(/^(actor|genre|title):\s*/i, "");
                            search.text = ["", "actor: ", "genre: "][currentIndex] + value;
                            search.focusInput();
                        }
                    }
                    MenuCombo {
                        visible: (root.mediaKind === "movies" || root.mediaKind === "tv") && search.text.toLowerCase().startsWith("genre:")
                        Layout.preferredWidth: root.unit * 13
                        model: ["Choose genre"].concat(Array.from(root.mediaGenres))
                        currentIndex: Math.max(0, root.mediaGenres.findIndex(genre => genre.toLowerCase() === search.text.replace(/^genre:\s*/i, "").trim().toLowerCase()) + 1)
                        enabled: root.ready && root.mediaGenres.length > 0
                        Accessible.name: "Movie or TV genre"
                        popup.height: Math.min(popup.implicitHeight, card.height * 0.55)
                        onActivated: {
                            if (currentIndex === 0) return;
                            search.text = "genre: " + currentText;
                            root.query = search.text;
                            root.load(false);
                            search.focusInput();
                        }
                    }
                    MenuButton { text: "Refresh"; enabled: root.ready && !root.loading; onClicked: root.load(false) }
                    MenuButton { text: "Search"; onClicked: { root.query = search.text.trim(); root.load(false); } }
                    MenuButton { visible: root.mediaKind === "anime"; text: root.filterCount > 0 ? "Filters (" + root.filterCount + ")" : "Filters"; selected: root.filterCount > 0; enabled: root.ready; onClicked: root.openFilters() }
                    MenuCombo {
                        id: categoryPicker
                        model: root.mediaKind === "anime" ? ["Popular", "Recently updated", "Top rated", "History"] : root.isYoutube ? ["For You", "History"] : ["Popular", "Featured", "New releases", "History"]
                        onActivated: { root.category = (root.mediaKind === "anime" ? ["most-popular", "recently-updated", "top-rated", "history"] : root.isYoutube ? ["for-you", "history"] : ["most-popular", "featured", "recently-updated", "history"])[currentIndex]; search.text = ""; root.query = ""; root.appliedFilters = ({}); root.draftFilters = ({}); root.load(false); }
                    }
                }
                GridView {
                    id: grid
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    model: shows
                    cellWidth: width / Math.max(1, Math.floor(width / (root.unit * (root.isYoutube ? 17 : 11))))
                    cellHeight: root.isYoutube ? cellWidth * 0.5625 + root.unit * 5 : cellWidth * 1.55
                    keyNavigationEnabled: true
                    onWidthChanged: fillGridTimer.restart()
                    onHeightChanged: fillGridTimer.restart()
                    onCellWidthChanged: fillGridTimer.restart()
                    onCellHeightChanged: fillGridTimer.restart()
                    onContentHeightChanged: fillGridTimer.restart()
                    onContentYChanged: root.loadNearBottom()
                    onMovementEnded: root.loadNearBottom()
                    Keys.onReturnPressed: { if (currentIndex >= 0) root.selectShow(shows.get(currentIndex)); }
                    Keys.onEnterPressed: { if (currentIndex >= 0) root.selectShow(shows.get(currentIndex)); }
                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_P && event.modifiers === Qt.NoModifier) {
                            root.playCard(currentIndex);
                            event.accepted = true;
                        }
                    }
                    Keys.onEscapePressed: root.back()
                    ScrollBar.vertical: ScrollBar {}
                    ColumnLayout {
                        anchors.centerIn: parent
                        width: parent.width * 0.8
                        visible: shows.count === 0 && !root.loading
                        spacing: root.unit
                        StyledText {
                            Layout.fillWidth: true
                            text: root.loadFailed ? "Could not load results" : "No results"
                            font.family: Styling.displayFont
                            font.pixelSize: Styling.fontSize(4)
                            font.bold: true
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.Wrap
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: root.message
                            color: Colors.overSurfaceVariant
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.Wrap
                        }
                    }
                    delegate: Item {
                        id: poster
                        required property int index
                        required property string title
                        required property string image
                        required property string description
                        required property string availabilityLabel
                        Accessible.name: title
                        width: grid.cellWidth
                        height: grid.cellHeight
                        StyledRect {
                            anchors.fill: parent
                            anchors.margins: root.unit * 0.4
                            variant: grid.currentIndex === poster.index ? "focus" : "common"
                            radius: Styling.radius(12)
                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: root.unit * 0.5
                                spacing: root.unit * 0.5
                                Image {
                                    source: poster.image
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    Layout.preferredHeight: root.isYoutube ? width * 0.5625 : -1
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    sourceSize.width: root.unit * (root.isYoutube ? 32 : 18)
                                    clip: true
                                    onStatusChanged: {
                                        if (status === Image.Error && source.toString().startsWith("https://")) root.send({action: "poster", id: shows.get(poster.index).id, url: source.toString()});
                                    }
                                }
                                StyledText {
                                    text: poster.title
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: root.unit * 2.8
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                }
                                StyledText {
                                    visible: root.mediaKind === "movies" || root.mediaKind === "tv"
                                    text: poster.availabilityLabel
                                    Layout.fillWidth: true
                                    maximumLineCount: 2
                                    wrapMode: Text.Wrap
                                    color: Colors.overSurfaceVariant
                                }
                                StyledText {
                                    visible: root.isYoutube
                                    text: poster.description
                                    Layout.fillWidth: true
                                    maximumLineCount: 1
                                    elide: Text.ElideRight
                                    color: Colors.overSurfaceVariant
                                }
                            }
                            MouseArea {
                                id: posterHover
                                anchors.fill: parent
                                hoverEnabled: true
                                onPositionChanged: { if (containsMouse) grid.currentIndex = poster.index; }
                                onClicked: { grid.currentIndex = poster.index; root.selectShow(shows.get(poster.index)); }
                            }
                            StyledToolTip {
                                show: posterHover.containsMouse || (grid.activeFocus && grid.currentIndex === poster.index)
                                tooltipText: poster.title
                            }
                            MenuButton {
                                anchors.top: parent.top
                                anchors.right: parent.right
                                anchors.margins: root.unit * 0.65
                                text: "▶ Play"
                                selected: true
                                enabled: root.ready
                                Accessible.name: "Play or resume " + poster.title
                                StyledToolTip {
                                    show: parent.hovered
                                    tooltipText: poster.title + " · Play or resume directly · P on a selected card"
                                }
                                onClicked: root.playCard(poster.index)
                            }
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    StyledText { Layout.fillWidth: true; text: root.message; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight }
                    MenuButton { text: "Load more"; visible: root.hasMore && !root.loading && !root.loadFailed; onClicked: root.load(true) }
                    MenuButton { text: "Retry"; visible: root.loadFailed; onClicked: root.load(shows.count > 0) }
                }
            }
            ColumnLayout {
                visible: root.pageView === "details"
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: root.unit
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: root.mediaKind === "movies" || (root.isYoutube && root.episodes.length <= 1)
                    Layout.preferredHeight: card.height * 0.43
                    Layout.maximumHeight: card.height * (root.mediaKind === "movies" ? 0.78 : root.isYoutube && root.episodes.length <= 1 ? 0.7 : 0.48)
                    Layout.minimumHeight: 0
                    spacing: root.unit * 1.5
                    Image {
                        source: root.selectedShow.image ?? ""
                        Layout.preferredWidth: root.unit * (root.isYoutube ? 26 : 14)
                        Layout.maximumWidth: card.width * 0.42
                        Layout.fillHeight: true
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        onStatusChanged: {
                            if (status === Image.Error && source.toString().startsWith("https://")) root.send({action: "poster", id: root.selectedShow.id, url: source.toString()});
                        }
                    }
                    ScrollView {
                        id: detailScroll
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 0
                        clip: true
                        contentWidth: availableWidth
                        ColumnLayout {
                            width: parent.width
                            spacing: root.unit
                            StyledText {
                                text: root.details.title || root.selectedShow.title || ""
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                font.family: Styling.displayFont
                                font.pixelSize: Styling.fontSize(5)
                                font.bold: true
                            }
                            StyledText {
                                visible: root.mediaKind === "movies" || root.mediaKind === "tv"
                                text: [root.details.year, root.details.runtime, root.details.rating ? "IMDb " + root.details.rating + " / 10" : ""].filter(Boolean).join(" · ")
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                color: Colors.primary
                            }
                            Flow {
                                Layout.fillWidth: true
                                spacing: root.unit * 0.5
                                visible: (root.details.genres?.length ?? 0) > 0
                                Repeater {
                                    model: root.details.genres ?? []
                                    delegate: MenuButton {
                                        required property string modelData
                                        text: modelData
                                        width: Math.min(implicitWidth, parent.width)
                                        Accessible.name: "Browse " + modelData + " titles"
                                        onClicked: root.browseCredit("genre", modelData)
                                    }
                                }
                            }
                            StyledText { text: root.isYoutube ? "Description" : "Overview"; font.bold: true }
                            StyledText {
                                text: root.details.description || root.selectedShow.description || (root.detailLoading ? "Loading information…" : "No description available")
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                textFormat: Text.PlainText
                            }
                            StyledText { visible: (root.details.cast?.length ?? 0) > 0; text: "Cast · select an actor to explore"; font.bold: true }
                            Flow {
                                Layout.fillWidth: true
                                spacing: root.unit * 0.5
                                visible: (root.details.cast?.length ?? 0) > 0
                                Repeater {
                                    model: root.details.cast ?? []
                                    delegate: MenuButton {
                                        required property string modelData
                                        text: modelData
                                        width: Math.min(implicitWidth, parent.width)
                                        Accessible.name: "Find titles with " + modelData
                                        onClicked: root.browseCredit("actor", modelData)
                                    }
                                }
                            }
                            StyledText {
                                visible: (root.details.directors?.length ?? 0) > 0
                                text: "Directed by " + (root.details.directors ?? []).join(", ")
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                            }
                            StyledText {
                                visible: !!root.details.country || !!root.details.released
                                text: [root.details.country, root.details.released ? "Released " + root.details.released : ""].filter(Boolean).join(" · ")
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                color: Colors.overSurfaceVariant
                            }
                            StyledText { visible: root.mediaKind !== "movies" && root.mediaKind !== "tv"; text: (root.details.metadata ?? []).join("\n"); Layout.fillWidth: true; wrapMode: Text.Wrap; color: Colors.overSurfaceVariant }
                            StyledText { visible: root.mediaKind === "movies" || root.mediaKind === "tv"; text: (root.selectedShow.availabilityLabel || "Availability not confirmed") + "\nCache checks do not verify playback. TV labels check the first episode; other episodes may differ."; Layout.fillWidth: true; wrapMode: Text.Wrap; color: Colors.overSurfaceVariant }
                        }
                    }
                }
                StyledText { visible: text.length > 0; text: root.details.warning ?? ""; Layout.fillWidth: true; wrapMode: Text.Wrap; color: Colors.overSurfaceVariant }
                RowLayout {
                    Layout.fillWidth: true
                    MenuCombo {
                        visible: (root.details.seasons?.length ?? 0) > (root.mediaKind === "anime" ? 1 : 0)
                        enabled: !root.detailLoading
                        model: (root.details.seasons ?? []).map(season => season.title)
                        currentIndex: Math.max(0, (root.details.seasons ?? []).findIndex(season => season.id === root.details.seasonId))
                        onActivated: root.chooseSeason(currentIndex)
                    }
                    StyledText { text: root.episodes.length + (root.isYoutube ? (root.episodes.length === 1 ? " video" : " videos") : root.mediaKind === "movies" ? " movie" : (root.episodes.length === 1 ? " episode" : " episodes")); Layout.fillWidth: true; font.bold: true }
                    MenuButton {
                        text: root.downloadActive ? "Downloading…" : "Download"
                        enabled: root.ready && !root.downloadActive && !!root.episodes[root.selectedEpisode]
                        onClicked: root.startDownload({action: "download", show: root.selectedShow, episode: root.episodes[root.selectedEpisode]})
                    }
                    MenuButton {
                        visible: root.mediaKind === "tv" && !!root.details.seasonId
                        enabled: root.ready && !root.detailLoading && !root.downloadActive && root.episodes.length > 0
                        text: "Download Season"
                        onClicked: root.startDownload({action: "download_season", show: root.selectedShow, seasonId: root.details.seasonId})
                    }
                    MenuButton {
                        id: playSelection
                        text: root.episodes.length ? (root.mediaKind === "movies" || root.isYoutube ? "Play" : "Play · " + root.episodeLabel(root.episodes[root.selectedEpisode])) : root.detailLoading ? "Loading…" : "Unavailable"
                        enabled: root.episodes.length > 0
                        selected: true
                        onClicked: root.send({action: "play", queue: root.youtubeQueue(), show: root.selectedShow, episodes: root.episodes, index: root.selectedEpisode})
                    }
                }
                GridView {
                    id: episodeGrid
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: root.mediaKind === "movies" ? 0 : root.unit * 7
                    visible: root.mediaKind !== "movies" && (!root.isYoutube || root.episodes.length > 1)
                    clip: true
                    model: root.episodes
                    keyNavigationEnabled: true
                    currentIndex: root.selectedEpisode
                    onCurrentIndexChanged: { if (currentIndex >= 0) root.selectedEpisode = currentIndex; }
                    Keys.onReturnPressed: { if (root.episodes.length) root.send({action: "play", queue: root.youtubeQueue(), show: root.selectedShow, episodes: root.episodes, index: root.selectedEpisode}); }
                    Keys.onEscapePressed: root.back()
                    cellWidth: width / Math.max(1, Math.floor(width / (root.unit * (root.mediaKind === "anime" ? 7 : 26))))
                    cellHeight: root.unit * 3.5
                    ScrollBar.vertical: ScrollBar {}
                    delegate: Item {
                        id: episode
                        required property int index
                        required property string modelData
                        width: episodeGrid.cellWidth
                        height: episodeGrid.cellHeight
                        MenuButton {
                            anchors.fill: parent
                            anchors.margins: root.unit * 0.25
                            text: root.mediaKind === "anime" ? "Ep " + episode.modelData : root.episodeLabel(episode.modelData)
                            selected: root.selectedEpisode === episode.index
                            onClicked: root.selectedEpisode = episode.index
                            onDoubleClicked: root.send({action: "play", queue: root.youtubeQueue(), show: root.selectedShow, episodes: root.episodes, index: episode.index})
                        }
                    }
                }
            }
            ColumnLayout {
                visible: root.pageView === "downloads"
                Layout.fillWidth: true
                Layout.fillHeight: true
                RowLayout {
                    Layout.fillWidth: true
                    StyledText {
                        Layout.fillWidth: true
                        text: root.downloadsError || (!root.ready ? "Connecting to playback service…"
                            : root.downloadsBusy ? "Loading downloads…"
                            : root.savedDownloads.files.length === 0 ? "No downloads yet"
                            : root.savedDownloads.files.length === 1 ? "1 file"
                            : root.savedDownloads.files.length + " files")
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                    }
                    MenuButton {
                        text: "Refresh"
                        enabled: root.ready && !root.downloadsBusy
                        onClicked: root.refreshDownloads()
                    }
                    MenuButton {
                        text: "Open Folder"
                        enabled: root.savedDownloads.folder.length > 0
                        onClicked: root.openDownloadUrl(root.savedDownloads.folder)
                    }
                }
                ListView {
                    id: downloadsList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: root.unit * 0.35
                    model: root.savedDownloads.files
                    keyNavigationEnabled: true
                    Keys.onReturnPressed: {
                        if (currentItem) root.openDownloadUrl(currentItem.modelData.url);
                    }
                    ScrollBar.vertical: ScrollBar {}
                    delegate: RowLayout {
                        id: downloadRow
                        required property var modelData
                        width: downloadsList.width - root.unit
                        MenuButton {
                            id: downloadTitle
                            Layout.fillWidth: true
                            text: downloadRow.modelData.name
                            selected: downloadsList.activeFocus && downloadRow.ListView.isCurrentItem
                            onClicked: root.openDownloadUrl(downloadRow.modelData.url)
                            contentItem: StyledText {
                                text: downloadTitle.text
                                textFormat: Text.PlainText
                                color: downloadTitle.selected ? Colors.overPrimary : Colors.overSurface
                                verticalAlignment: Text.AlignVCenter
                                elide: Text.ElideMiddle
                            }
                        }
                        MenuButton {
                            text: "Play"
                            Accessible.name: "Play " + downloadRow.modelData.name
                            onClicked: root.openDownloadUrl(downloadRow.modelData.url)
                        }
                        MenuButton {
                            text: "Delete"
                            Accessible.name: "Delete " + downloadRow.modelData.name
                            enabled: root.ready && !root.trashDownloadBusy
                            onClicked: {
                                trashDownloadPrompt.fileName = downloadRow.modelData.name;
                                trashDownloadPrompt.open();
                            }
                        }
                    }
                }
                Popup {
                    id: trashDownloadPrompt
                    property string fileName: ""
                    parent: card
                    anchors.centerIn: parent
                    width: Math.min(card.width - 2 * root.unit, root.unit * 36)
                    padding: root.unit
                    modal: true
                    focus: true
                    closePolicy: Popup.CloseOnEscape
                    onOpened: cancelTrashButton.forceActiveFocus()
                    background: StyledRect { variant: "popup"; radius: Styling.radius(12) }
                    contentItem: ColumnLayout {
                        StyledText { text: "Move this download to Trash?"; font.bold: true }
                        StyledText {
                            Layout.fillWidth: true
                            text: trashDownloadPrompt.fileName
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                        }
                        RowLayout {
                            Layout.alignment: Qt.AlignRight
                            MenuButton {
                                id: cancelTrashButton
                                text: "Cancel"
                                onClicked: trashDownloadPrompt.close()
                            }
                            MenuButton {
                                text: "Move to Trash"
                                enabled: root.ready && !root.trashDownloadBusy
                                onClicked: {
                                    root.trashDownloadBusy = true;
                                    root.downloadsError = "";
                                    root.send({action: "trash_download", name: trashDownloadPrompt.fileName});
                                    trashDownloadPrompt.close();
                                }
                            }
                        }
                    }
                }
            }
            ColumnLayout {
                visible: root.pageView === "filters"
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: root.unit * 1.2
                StyledText {
                    Layout.fillWidth: true
                    text: "Combine filters with your search, or leave the search empty to browse matching shows."
                    wrapMode: Text.Wrap
                    color: Colors.overSurfaceVariant
                }
                ScrollView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: availableWidth
                    GridLayout {
                        width: parent.width
                        columns: width < root.unit * 48 ? 2 : 3
                        columnSpacing: root.unit * 1.5
                        rowSpacing: root.unit * 1.5
                        Repeater {
                            model: root.filterOptions
                            delegate: ColumnLayout {
                                id: filterField
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: root.unit * 0.5
                                StyledText { text: filterField.modelData.label; font.bold: true }
                                MenuCombo {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    model: filterField.modelData.options
                                    textRole: "label"
                                    valueRole: "value"
                                    currentIndex: Math.max(0, filterField.modelData.options.findIndex(option => option.value === (root.draftFilters[filterField.modelData.key] ?? "")))
                                    onActivated: root.setDraftFilter(filterField.modelData.key, currentValue)
                                    Accessible.name: filterField.modelData.label
                                    popup.height: Math.min(popup.implicitHeight, card.height * 0.55)
                                }
                            }
                        }
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    text: "From year and To year set the release-date range. Language filters source availability; playback audio is chosen in Settings. Browse categories clear the active filters."
                    wrapMode: Text.Wrap
                    color: Colors.overSurfaceVariant
                }
                StyledText {
                    visible: Boolean(root.draftFilters.sy && root.draftFilters.ey && Number(root.draftFilters.sy) > Number(root.draftFilters.ey))
                    text: "From year must be earlier than or equal to To year."
                    color: Colors.error
                }
                RowLayout {
                    Layout.fillWidth: true
                    MenuButton { text: "Reset filters"; onClicked: root.draftFilters = ({}) }
                    Item { Layout.fillWidth: true }
                    MenuButton {
                        text: "Apply filters"
                        selected: true
                        enabled: root.ready && !(root.draftFilters.sy && root.draftFilters.ey && Number(root.draftFilters.sy) > Number(root.draftFilters.ey))
                        onClicked: root.applyFilters()
                    }
                }
            }
            RowLayout {
                visible: root.pageView === "settings"
                Layout.fillWidth: true
                Repeater {
                    model: [{id: "general", title: "Playback"}, {id: "subtitles", title: "Subtitles"}, {id: "youtube", title: "YouTube account"}, {id: "sources", title: "Movie & TV sources"}]
                    delegate: MenuButton {
                        required property var modelData
                        Layout.fillWidth: true
                        text: modelData.title
                        selected: root.settingsSection === modelData.id
                        onClicked: { root.settingsSection = modelData.id; settingsScroll.contentItem.contentY = 0; }
                    }
                }
            }
            StyledText {
                visible: root.pageView === "settings" && (root.settingsError.length > 0 || root.settingsInFlight !== 0)
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: root.settingsError || "Saving settings…"
                color: root.settingsError ? Colors.error : Colors.overSurfaceVariant
            }
            ScrollView {
                id: settingsScroll
                enabled: root.ready
                visible: root.pageView === "settings"
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: availableWidth
                ColumnLayout {
                    width: parent.width
                    spacing: root.unit * 1.2
                ColumnLayout {
                    visible: root.settingsSection === "youtube"
                    Layout.fillWidth: true
                    spacing: root.unit * 0.5
                    RowLayout {
                        Layout.fillWidth: true
                        StyledText { text: "YouTube recommendations"; font.bold: true; Layout.fillWidth: true }
                        MenuButton {
                            text: "Check account"
                            enabled: root.ready && !root.loading && !root.youtubeBusy
                            onClicked: { root.send({action: "youtube_account"}); }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        MenuCombo {
                            id: youtubeBrowser
                            Layout.fillWidth: true
                            model: (root.youtubeAccount.browsers ?? []).map(row => row.label)
                            currentIndex: Math.max(0, (root.youtubeAccount.browsers ?? []).findIndex(row => row.id === root.youtubeAccount.browser))
                            enabled: !root.youtubeBusy
                            Accessible.name: "YouTube browser profile"
                        }
                        MenuButton {
                            text: "Sign in in browser"
                            enabled: root.ready && !root.youtubeBusy
                            onClicked: Qt.openUrlExternally("https://www.youtube.com/")
                        }
                        MenuButton {
                            text: root.youtubeBusy ? "Connecting…" : "Connect selected profile"
                            enabled: root.ready && !root.youtubeBusy && (root.youtubeAccount.browsers ?? []).length > 0
                            onClicked: {
                                root.youtubeBusy = true;
                                root.send({action: "youtube_connect", browser: root.youtubeAccount.browsers[youtubeBrowser.currentIndex].id});
                            }
                        }
                        MenuButton {
                            text: "Disconnect"
                            visible: root.youtubeAccount.connected ?? false
                            enabled: root.ready && !root.youtubeBusy
                            onClicked: { root.youtubeBusy = true; root.send({action: "youtube_disconnect"}); }
                        }
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: root.youtubeAccount.text ?? ""
                        color: Colors.overSurfaceVariant
                        wrapMode: Text.Wrap
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: "Choose the browser profile you use for YouTube. Sign in there, then connect it here to load your For You recommendations. Playback quality and automatic advance are in Playback."
                        color: Colors.overSurfaceVariant
                        wrapMode: Text.Wrap
                    }
                }
                    ColumnLayout {
                        visible: root.settingsSection === "sources"
                        Layout.fillWidth: true
                        spacing: root.unit
                    StyledText { text: "TorBox"; font.bold: true }
                    StyledText {
                        text: root.torbox.text ?? "TorBox is not connected."
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        color: Colors.overSurfaceVariant
                    }
                    StyledText {
                        visible: !!root.torbox.code && !root.torbox.connected
                        text: "Sign-in code: " + (root.torbox.code ?? "")
                        Layout.fillWidth: true
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        MenuButton {
                            text: root.torboxBusy ? "Connecting…" : "Connect TorBox"
                            enabled: root.ready && !root.torboxBusy
                            onClicked: { root.torboxBusy = true; root.send({action: "torbox_connect"}); }
                        }
                        MenuButton {
                            text: "Check connection"
                            enabled: root.ready && !root.torboxBusy
                            onClicked: { root.torboxBusy = true; root.send({action: "torbox_check"}); }
                        }
                        MenuButton {
                            text: root.torbox.connected ? "Disconnect" : "Cancel sign-in"
                            enabled: root.ready
                            onClicked: { torboxKey.text = ""; root.send({action: "torbox_disconnect"}); }
                        }
                    }
                    StyledText {
                        text: "Connect your TorBox account and approve Media Browser on the TorBox website. You can also connect with an API key below."
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        color: Colors.overSurfaceVariant
                    }
                    RowLayout {
                        MenuButton { text: "Open TorBox"; onClicked: { Qt.openUrlExternally("https://torbox.app"); root.opened = false; } }
                        MenuButton { text: root.torboxManual ? "Hide API key entry" : "Use API key instead"; onClicked: { root.torboxManual = !root.torboxManual; torboxKey.text = ""; } }
                    }
                    RowLayout {
                        visible: root.torboxManual
                        Layout.fillWidth: true
                        TextField {
                            id: torboxKey
                            Layout.fillWidth: true
                            placeholderText: "TorBox API key"
                            echoMode: TextInput.Password
                            color: Colors.overSurface
                            placeholderTextColor: Colors.overSurfaceVariant
                            Accessible.name: "TorBox API key"
                            background: Rectangle { color: Colors.surface; radius: root.unit * 0.6; border.width: Config.controlBorderWidth; border.color: Colors.overSurfaceVariant }
                        }
                        MenuButton {
                            text: "Connect key"
                            enabled: root.ready && !root.torboxBusy && torboxKey.text.trim().length > 0
                            onClicked: { root.torboxBusy = true; root.send({action: "torbox_key", key: torboxKey.text.trim()}); torboxKey.text = ""; }
                        }
                    }
                    StyledText {
                        text: root.torbox.connected ? "Connected: movies and TV use files available in your TorBox cache." : "Without TorBox, movies and TV use free streaming sources. Some titles may be unavailable."
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        color: Colors.overSurfaceVariant
                    }
                    }
                    ColumnLayout {
                        visible: root.settingsSection === "general"
                        Layout.fillWidth: true
                        spacing: root.unit
                        enabled: root.ready
                        StyledText { text: "Video & audio"; font.bold: true }
                        StyledText {
                            text: "Settings save automatically. Video quality and anime audio apply to the next video you open."
                            Layout.fillWidth: true; wrapMode: Text.Wrap; color: Colors.overSurfaceVariant
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            StyledText { text: "Video quality"; Layout.preferredWidth: root.unit * 12 }
                            MenuCombo {
                                Layout.fillWidth: true
                                readonly property var values: ["best", "1080p", "720p", "480p", "worst"]
                                model: ["Best available", "Up to 1080p · Full HD", "Up to 720p · HD", "Up to 480p · SD", "Lowest · save data"]
                                currentIndex: Math.max(0, values.indexOf(root.settings.quality ?? "best"))
                                onActivated: root.updateSetting("quality", values[currentIndex])
                                Accessible.name: "Video quality"
                            }
                        }
                        StyledText {
                            text: "Uses the highest available resolution within your limit. Lower quality uses less data; source availability can limit resolution."
                            Layout.fillWidth: true; wrapMode: Text.Wrap; color: Colors.overSurfaceVariant
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            StyledText { text: "Anime audio"; Layout.preferredWidth: root.unit * 12 }
                            MenuCombo {
                                Layout.fillWidth: true
                                model: ["Original audio · subtitled", "English dub"]
                                currentIndex: root.settings.mode === "dub" ? 1 : 0
                                onActivated: root.updateSetting("mode", currentIndex === 1 ? "dub" : "sub")
                                Accessible.name: "Anime audio"
                            }
                        }
                        MediaCheckBox {
                            Layout.fillWidth: true
                            text: "Start fullscreen"
                            checked: root.settings.fullscreen ?? false
                            onToggled: root.updateSetting("fullscreen", checked)
                        }
                        MediaCheckBox {
                            Layout.fillWidth: true
                            text: "Reduce loud audio peaks"
                            checked: root.settings.audio_normalization ?? true
                            onToggled: root.updateSetting("audio_normalization", checked)
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            StyledText { text: "Starting volume"; Layout.preferredWidth: root.unit * 12 }
                            MediaSlider {
                                Layout.fillWidth: true
                                from: 5; to: 100; stepSize: 5; value: root.settings.volume ?? 80
                                onMoved: root.updateSetting("volume", Math.round(value))
                                Accessible.name: "Starting volume"
                            }
                            StyledText { text: (root.settings.volume ?? 80) + "%" }
                        }
                        StyledText {
                            text: "Fullscreen, audio leveling and starting volume apply when a new player session starts."
                            Layout.fillWidth: true; wrapMode: Text.Wrap; color: Colors.overSurfaceVariant
                        }
                        StyledText { text: "When a video ends"; font.bold: true }
                        MediaCheckBox {
                            Layout.fillWidth: true
                            text: "YouTube: play the next video automatically"
                            checked: root.settings.youtube_auto_next ?? true
                            onToggled: root.updateSetting("youtube_auto_next", checked)
                        }
                        MediaCheckBox {
                            Layout.fillWidth: true
                            text: "Episodes: prepare the next episode and pause"
                            checked: root.settings.auto_next ?? true
                            onToggled: root.updateSetting("auto_next", checked)
                        }
                        StyledText {
                            text: "YouTube follows the loaded feed or playlist. Episodes wait for you to press Play. Turn either option off to stop at the end."
                            Layout.fillWidth: true; wrapMode: Text.Wrap; color: Colors.overSurfaceVariant
                        }
                    }
                    ColumnLayout {
                        visible: root.settingsSection === "subtitles"
                        Layout.fillWidth: true
                        spacing: root.unit
                        enabled: root.ready
                        StyledText { text: "Subtitles"; font.bold: true }
                        MediaCheckBox {
                            Layout.fillWidth: true
                            text: "Generate English subtitles when needed"
                            palette.windowText: Colors.overSurface
                            checked: root.settings.live_subtitles ?? true
                            onToggled: root.updateSetting("live_subtitles", checked)
                        }
                        WhisperModePicker {
                            objectName: "whisper-mode-settings"
                            language: root.settings.caption_language ?? "auto"
                            onLanguageSelected: language => root.updateSetting("caption_language", language)
                            Layout.fillWidth: true
                        }
                        StyledText {
                            text: "Whisper generates English subtitles on this computer. Choose English for English-only audio, especially on slower computers. Auto detects each spoken passage, so it can follow language changes. YouTube uses its own captions."
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            color: Colors.overSurfaceVariant
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            StyledText { text: "Subtitle font"; Layout.preferredWidth: root.unit * 10 }
                            MenuCombo {
                                Layout.fillWidth: true
                                model: ["OpenDyslexic", "Noto Sans", "Noto Serif", "DejaVu Sans"]
                                currentIndex: Math.max(0, model.indexOf(root.settings.subtitle_font ?? "OpenDyslexic"))
                                enabled: root.ready
                                onActivated: root.updateSetting("subtitle_font", currentText)
                                Accessible.name: "Subtitle font"
                            }
                        }
                        StyledText {
                            text: "The font applies when a new player session starts."
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            color: Colors.overSurfaceVariant
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            StyledText { text: "Subtitle timing"; Layout.preferredWidth: root.unit * 10 }
                            MediaSlider {
                                Layout.fillWidth: true
                                from: -10; to: 10; stepSize: 0.1
                                value: root.settings.caption_delay ?? 0
                                onMoved: root.updateSetting("caption_delay", Math.round(value * 10) / 10)
                                Accessible.name: "Generated subtitle delay in seconds"
                            }
                            StyledText { text: Number(root.settings.caption_delay ?? 0).toFixed(1) + " s" }
                            MenuButton { text: "Reset"; onClicked: root.updateSetting("caption_delay", 0) }
                        }
                        StyledText {
                            text: "Move right for later captions or left for earlier captions. Timing applies immediately to generated subtitles; YouTube captions are unaffected."
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            color: Colors.overSurfaceVariant
                        }
                    }
                }
            }
            RowLayout {
                visible: root.downloadActive || root.downloadStatus.length > 0
                Layout.fillWidth: true
                StyledText {
                    text: root.downloadStatus
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    color: Colors.overSurfaceVariant
                }
                MenuButton {
                    text: "Stop Download"
                    visible: root.downloadActive
                    enabled: root.ready
                    onClicked: root.send({action: "stop_download"})
                }
            }
            StyledText {
                visible: root.captionStatus.length > 0
                text: root.captionStatus + (root.subtitlesOff ? " · Subtitles are off in the player" : "")
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                color: Colors.overSurfaceVariant
            }
            RowLayout {
                visible: root.playback.length > 0 || root.nextEpisodeAvailable
                Layout.fillWidth: true
                StyledText { text: root.playback; Layout.fillWidth: true; maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight }
                MenuButton {
                    text: root.nextEpisodeLabel
                    visible: root.nextEpisodeAvailable
                    Accessible.name: root.nextEpisodeLabel + (root.nextEpisodeTitle ? ": " + root.nextEpisodeTitle : "")
                    ToolTip.visible: hovered && root.nextEpisodeTitle.length > 0
                    ToolTip.text: root.nextEpisodeTitle
                    onClicked: root.send({action: "next_episode"})
                }
                MenuButton { text: "Play"; visible: root.playbackPaused && !root.nextEpisodeResumesPlayback; selected: true; onClicked: root.send({action: "resume"}) }
                MenuButton {
                    id: subtitleButton
                    objectName: "playback-subtitles-button"
                    readonly property var tracks: root.subtitleTracks.options ?? []
                    readonly property string sourceLabel: tracks.find(track => track.id === root.subtitleTracks.selected)?.label ?? "Off"
                    readonly property bool whisper: root.subtitleTracks.selected === "whisper"
                    readonly property string modeLabel: ({en: "English", es: "Spanish", fr: "French", de: "German", auto: "Auto"})[root.settings.caption_language] ?? "Auto"
                    text: "Subtitles · " + (whisper ? "Whisper · " + modeLabel : sourceLabel)
                          + (root.subtitleTracks.failed ? " · unavailable" : root.subtitleTracks.generating ? " · preparing" : "")
                    Layout.maximumWidth: card.width * 0.45
                    enabled: root.ready && (root.subtitleTracks.available ?? false)
                    selected: subtitlePanel.visible
                    onClicked: subtitlePanel.visible ? subtitlePanel.close() : subtitlePanel.open()
                    onEnabledChanged: if (!enabled) subtitlePanel.close()
                    onVisibleChanged: if (!visible) subtitlePanel.close()

                    Popup {
                        id: subtitlePanel
                        objectName: "playback-subtitles-panel"
                        x: Math.max(-subtitleButton.mapToItem(card, 0, 0).x + root.unit, subtitleButton.width - width)
                        y: -height - root.unit * 0.5
                        width: Math.min(card.width - 2 * root.unit, root.unit * 38)
                        padding: root.unit
                        focus: true
                        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
                        background: StyledRect { variant: "popup"; radius: Styling.radius(12) }
                        onOpened: sourceList.forceActiveFocus()
                        contentItem: ColumnLayout {
                            spacing: root.unit * 0.5
                            StyledText { text: "Subtitle source"; font.bold: true }
                            ListView {
                                id: sourceList
                                objectName: "playback-subtitle-sources"
                                Layout.fillWidth: true
                                Layout.preferredHeight: Math.min(contentHeight, card.height * 0.35)
                                clip: true
                                model: subtitleButton.tracks
                                currentIndex: model.findIndex(track => track.id === root.subtitleTracks.selected)
                                keyNavigationEnabled: true
                                Keys.onReturnPressed: if (currentItem) currentItem.clicked()
                                Keys.onEnterPressed: if (currentItem) currentItem.clicked()
                                Keys.onSpacePressed: if (currentItem) currentItem.clicked()
                                delegate: MenuButton {
                                    id: sourceRow
                                    required property var modelData
                                    width: sourceList.width
                                    text: modelData.label
                                    selected: root.subtitleTracks.selected === modelData.id
                                    activeFocusOnTab: false
                                    Accessible.checkable: true
                                    Accessible.checked: selected
                                    background: StyledRect {
                                        variant: sourceRow.selected ? "primary" : sourceRow.hovered || sourceRow.ListView.isCurrentItem && sourceList.activeFocus ? "focus" : "common"
                                        radius: Styling.radius(8)
                                    }
                                    onClicked: root.send({action: "subtitle_source", source: modelData.id})
                                }
                                ScrollIndicator.vertical: ScrollIndicator {}
                            }
                            WhisperModePicker {
                                objectName: "whisper-mode-playback"
                                language: root.settings.caption_language ?? "auto"
                                onLanguageSelected: language => root.updateSetting("caption_language", language)
                                columns: 1
                                Layout.fillWidth: true
                                visible: subtitleButton.whisper
                            }
                        }
                    }
                }
                MenuButton { text: "Stop"; onClicked: root.send({action: "stop"}) }
            }
            RowLayout {
                visible: root.ready && (root.seekAvailable || root.introAvailable)
                MenuButton { text: "Skip Intro"; visible: root.introAvailable; onClicked: root.send({action: "skip_intro"}) }
                MenuButton { text: "−10 s"; Accessible.name: "Skip back 10 seconds"; visible: root.seekAvailable; onClicked: root.send({action: "skip", direction: "back"}) }
                MenuButton { text: "+10 s"; Accessible.name: "Skip forward 10 seconds"; visible: root.seekAvailable; onClicked: root.send({action: "skip", direction: "forward"}) }
                StyledText { text: root.seekTargetText; font.bold: true }
            }
        }
    }
}
