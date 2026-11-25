pragma Singleton
pragma ComponentBehavior: Bound

import QtQml.Models
import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import qs.config

Singleton {
    id: root

    // --- Properties ---
    property MprisPlayer trackedPlayer: null
    onTrackedPlayerChanged: root.saveLastPlayer()
    property list<MprisPlayer> filteredPlayers: {
        const filtered = Mpris.players.values.filter(player => {
            const dbusName = (player.dbusName || "").toLowerCase();
            if (!Config.bar.enableFirefoxPlayer && dbusName.includes("firefox")) {
                return false;
            }
            return true;
        });
        return filtered;
    }

    property MprisPlayer activePlayer: trackedPlayer ? trackedPlayer : (filteredPlayers.length > 0 ? filteredPlayers[0] : null)

    
    property bool isInitializing: true
    property string cachedDbusName: ""

    property bool isPlaying: activePlayer ? activePlayer.isPlaying : false
    property bool canTogglePlaying: activePlayer ? activePlayer.canTogglePlaying : false
    property bool canGoPrevious: !!activePlayer && !!previousPlayer(activePlayer)
    property bool canGoNext: !!activePlayer && !!nextPlayer(activePlayer)
    property bool canChangeVolume: activePlayer && activePlayer.volumeSupported && activePlayer.canControl
    property bool loopSupported: activePlayer && activePlayer.loopSupported && activePlayer.canControl
    property int loopState: activePlayer ? activePlayer.loopState : (typeof MprisLoopState !== 'undefined' ? MprisLoopState.None : 0)
    property bool shuffleSupported: activePlayer && activePlayer.shuffleSupported && activePlayer.canControl
    property bool hasShuffle: activePlayer ? activePlayer.shuffle : false
    readonly property string trackTitle: activePlayer ? (activePlayer.trackTitle || "") : ""
    readonly property string trackArtists: activePlayer ? (activePlayer.trackArtists || "") : ""
    property var likedTracks: StateService.get("likedTracks", [])
    readonly property string trackKey: trackTitle ? JSON.stringify([trackArtists, trackTitle, activePlayer?.trackAlbum || ""]) : ""
    readonly property bool liked: likedTracks.includes(trackKey)
    function toggleLike() {
        if (!trackKey || !StateService.initialized) return;
        likedTracks = liked ? likedTracks.filter(key => key !== trackKey) : likedTracks.concat([trackKey]);
        StateService.set("likedTracks", likedTracks);
    }

    readonly property real position: activePlayer ? (activePlayer.position ?? 0.0) : 0.0
    readonly property real length: activePlayer ? (activePlayer.length ?? 0.0) : 0.0
    readonly property real progress: (length > 0) ? Math.max(0.0, Math.min(1.0, position / length)) : 0.0

    Timer {
        id: positionTicker
        interval: 250
        running: root.isPlaying
        repeat: true
        onTriggered: {
            if (root.activePlayer) {
                root.activePlayer.positionChanged();
            }
        }
    }

    onIsPlayingChanged: {
        if (isPlaying && activePlayer) {
            activePlayer.positionChanged();
        }
    }

    // --- Handlers ---
    onFilteredPlayersChanged: {
        if (root.isInitializing && root.cachedDbusName && root.filteredPlayers.length > 0) {
            for (let i = 0; i < root.filteredPlayers.length; i++) {
                const player = root.filteredPlayers[i];
                if (player.dbusName === root.cachedDbusName) {
                    root.trackedPlayer = player;
                    root.isInitializing = false;
                    return;
                }
            }
        }
    }

    Component.onCompleted: {
        root.cachedDbusName = StateService.get("lastPlayerDbusName", "");
        if (StateService.initialized) {
            root.loadLastPlayer();
        }
    }

    Connections {
        target: StateService
        function onStateLoaded() {
            root.likedTracks = StateService.get("likedTracks", []);
            root.cachedDbusName = StateService.get("lastPlayerDbusName", "");
            root.loadLastPlayer();
        }
    }

    // --- Functions ---
    function loadLastPlayer() {
        if (!root.cachedDbusName) {
            root.isInitializing = false;
            return;
        }

        for (let i = 0; i < root.filteredPlayers.length; i++) {
            const player = root.filteredPlayers[i];
            if (player.dbusName === root.cachedDbusName) {
                root.trackedPlayer = player;
                root.isInitializing = false;
                return;
            }
        }
    }

    function saveLastPlayer() {
        if (!root.trackedPlayer || root.isInitializing)
            return;

        StateService.set("lastPlayerDbusName", root.trackedPlayer.dbusName);
    }

    function togglePlaying() {
        if (root.canTogglePlaying)
            root.activePlayer.togglePlaying();
    }

    function previous() {
        previousPlayer(activePlayer)?.previous();
    }

    function previousPlayer(player) {
        return suggestionPlayer(player) || (player?.canGoPrevious ? player : null);
    }

    function nextPlayer(player) {
        return suggestionPlayer(player) || (player?.canGoNext ? player : null);
    }

    function suggestionPlayer(player) {
        if (!player) return null;
        if ((player.dbusName || "").toLowerCase().includes("spotify")) {
            const uri = player.metadata["xesam:url"];
            const music = filteredPlayers.find(candidate => candidate.dbusName === "org.mpris.MediaPlayer2.enclosure_music");
            if (uri && music?.metadata["enclosure:suggestionNextFor"] === uri) return music;
        }
        return null;
    }

    function next() {
        nextPlayer(activePlayer)?.next();
    }

    function setLoopState(loopState) {
        if (root.loopSupported) {
            root.activePlayer.loopState = loopState;
        }
    }

    function setShuffle(shuffle) {
        if (root.shuffleSupported) {
            root.activePlayer.shuffle = shuffle;
        }
    }

    function setActivePlayer(player) {
        const targetPlayer = player ? player : (root.filteredPlayers.length > 0 ? root.filteredPlayers[0] : null);

        root.trackedPlayer = targetPlayer;
        root.saveLastPlayer();
    }

    function cyclePlayer(direction) {
        const players = root.filteredPlayers;
        if (players.length === 0)
            return;

        const currentIndex = players.indexOf(root.activePlayer);
        let newIndex;

        if (direction > 0) {
            newIndex = (currentIndex + 1) % players.length;
        } else {
            newIndex = (currentIndex - 1 + players.length) % players.length;
        }

        root.trackedPlayer = players[newIndex];
        root.saveLastPlayer();
    }

    // --- Components ---
    Instantiator {
        model: Mpris.players
        delegate: QtObject {
            required property MprisPlayer modelData

            property Connections playerConnections: Connections {
                target: modelData

                function onPlaybackStateChanged() {
                    const dbusName = (modelData.dbusName || "").toLowerCase();
                    const shouldIgnore = !Config.bar.enableFirefoxPlayer && dbusName.includes("firefox");

                    if (!shouldIgnore && modelData.isPlaying) {
                        root.trackedPlayer = modelData;
                    }
                }

                Component.onCompleted: {
                    const dbusName = (modelData.dbusName || "").toLowerCase();
                    const shouldIgnore = !Config.bar.enableFirefoxPlayer && dbusName.includes("firefox");

                    if (!shouldIgnore && (root.trackedPlayer == null || modelData.isPlaying)) {
                        root.trackedPlayer = modelData;
                    }
                }

                Component.onDestruction: {
                    if (root.trackedPlayer === modelData) {
                        for (let i = 0; i < root.filteredPlayers.length; i++) {
                            const player = root.filteredPlayers[i];
                            if (player.isPlaying) {
                                root.trackedPlayer = player;
                                break;
                            }
                        }

                        if (root.trackedPlayer === modelData) {
                            root.trackedPlayer = root.filteredPlayers.length > 0 ? root.filteredPlayers[0] : null;
                        }
                    }
                }
            }
        }
    }
}
