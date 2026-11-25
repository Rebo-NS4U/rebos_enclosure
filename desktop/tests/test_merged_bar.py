"""Exercise centered bar geometry, circular controls and expanding panels offscreen."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

APP = Path(__file__).resolve().parents[2] / 'system/apps/shell'
HARNESS = '''import QtQuick
import QtTest
import Quickshell
import qs.config
import qs.modules.theme
import qs.modules.services
import qs.modules.bar.layouts
ShellRoot {
 FloatingWindow {
  visible: true; implicitWidth: 1920; implicitHeight: 1200
  Item { id: host; width: 1920; height: 1200 }
  TestCase { id: tester; when: false }
  Timer { interval: 600; running: true; onTriggered: {
   try {
    Config.animDuration = 0;
    Config.bar.pinned = true;
    for (const name of ["IslandBar", "DefaultBar"]) {
     const component = Qt.createComponent("modules/bar/layouts/" + name + ".qml");
     if (component.status !== Component.Ready) throw Error(component.errorString());
     const bar = component.createObject(host, {screen: Quickshell.screens[0]});
     if (!bar) throw Error("Could not create " + name);
     tester.wait(100);
     for (const [size, height] of [[1920, 1200], [640, 540]]) {
      host.width = size; host.height = height; tester.wait(50);
      if (bar.targetWidth <= 0 || bar.targetWidth >= size - 32)
       throw Error(name + " should stay compact: " + bar.targetWidth);
      const body = tester.findChild(bar, "typing-island-container");
      if (!body || Math.abs(body.x + body.width / 2 - size / 2) > 1)
       throw Error(name + " is not centered");
      const control = tester.findChild(bar, "bar-controls");
      if (!control || !control.flat || control.width <= 0 || control.height <= 0)
       throw Error(name + " missing the combined bar control");
      const pos = control.mapToItem(bar, 0, 0);
      if (pos.x < body.x || pos.x + control.width > body.x + body.width)
       throw Error("Controls button outside bar");
      for (const mode of ["dashboard", "devices", "wifi", "bluetooth", "stats", "alerts", "wallpapers", "weather", "media", "calendar", "timer", "apps"]) {
       const lazy = tester.findChild(bar, "island-lazy-" + mode);
       if (lazy && lazy.item) throw Error(mode + " eagerly loaded while closed");
       if (mode === "devices") {
        bar.expand("dashboard"); tester.wait(50);
        const entry = tester.findChild(bar, "dashboard-controls");
        entry.forceActiveFocus(); tester.keyClick(Qt.Key_Space);
       } else {
        bar.expand(mode);
       }
       tester.wait(50);
       if (lazy && (!lazy.active || !lazy.item)) throw Error(mode + " failed to load");
       if (mode === "devices") {
        const sound = tester.findChild(lazy.item, "controls-sound");
        const mic = tester.findChild(lazy.item, "controls-microphone");
        const battery = tester.findChild(lazy.item, "controls-battery");
        const viewport = tester.findChild(lazy.item, "controls-page-viewport");
        if (!sound?.visible || !mic?.visible || !battery?.visible ||
            bar.targetWidth !== Math.min(Styling.spacing(920), size - 32))
         throw Error("All three sections must appear together");
        for (const section of [sound, mic]) {
         const heading = tester.findChild(section, "audio-applications-heading");
         if (!heading || heading.visible)
          throw Error("Idle audio sections must omit empty app controls");
        }
        if (size === 1920 ? mic.x <= sound.x || mic.y !== sound.y
                          : mic.x !== sound.x || mic.y <= sound.y || !viewport.interactive)
         throw Error("Controls must reflow and scroll on a small display");
        if (battery.y < mic.y + mic.height || battery.x !== sound.x)
         throw Error("Battery must appear below audio controls");
       }
       if (mode === "stats" && lazy?.item?.objectName !== "compact-resource-monitor")
        throw Error("Resource monitor failed to load");
       if (!bar.islandActive || bar.targetWidth > size - 32 || bar.targetHeight > height - 32 || bar.targetHeight <= 36)
        throw Error(name + " has incorrect menu size for " + mode);
       if (Math.abs(body.x + body.width / 2 - size / 2) > 1 ||
           body.y !== 0 || bar.barHitbox.y !== 0 || bar.barHitbox.height !== body.height)
        throw Error(mode + " did not stay attached to the top edge");
       if (lazy && (lazy.item.width !== body.width || lazy.item.height !== body.height))
        throw Error(mode + " content does not fit its menu");
       if (mode === "dashboard") {
        const dashboard = tester.findChild(bar, "islandDashboard");
        const controlsTile = tester.findChild(bar, "dashboard-controls");
        const shortcut = controlsTile.mapToItem(dashboard, 0, 0);
        const connections = tester.findChild(bar, "dashboard-connection-row");
        if (Math.abs(connections.height - controlsTile.height) > 1 ||
            connections.children.some(card => Math.abs(card.height - controlsTile.height) > 1))
         throw Error("Connection cards must match the Controls tile height");
        const tiles = tester.findChild(bar, "dashboard-shortcuts");
        const devices = tester.findChild(bar, "dashboard-device-controls");
        const controls = devices.mapToItem(dashboard, 0, 0);
        if (bar.targetWidth !== Math.min(Styling.spacing(780), size - 32) ||
            (size === 1920 ? controls.x <= shortcut.x || controls.y !== shortcut.y
                           : controls.x !== shortcut.x || controls.y <= shortcut.y))
         throw Error("Dashboard groups must stack at narrow widths");
        if (Math.abs(tiles.width - devices.width) > 1 ||
            (size === 1920 && Math.abs(tiles.height - devices.height) > 1))
         throw Error("Dashboard groups must balance at each width");
        const viewport = tester.findChild(bar, "dashboard-menu-viewport");
        if (size === 640 && (!viewport.interactive || viewport.contentHeight <= viewport.height))
         throw Error("Dashboard must expose overflow through scrolling");
       }
       bar.collapse(); tester.wait(50);
       if (lazy && (lazy.active || lazy.item)) throw Error(mode + " retained controls after close");
       if (bar.islandActive || (bar.targetWidth <= 0 || bar.targetWidth >= size - 32)) throw Error("Failed to collapse: " + bar.currentMode + " width=" + bar.targetWidth);
      }
      control.activated(); tester.wait(50);
      if (bar.currentMode !== "dashboard")
       throw Error("The bar control must open the shared page");
      bar.expand("devices"); tester.wait(50);
      const volume = tester.findChild(bar, "controls-volSlider");
      volume.forceActiveFocus();
      tester.keyClick(Qt.Key_End);
      tester.keyClick(Qt.Key_Left);
      if (!volume.activeFocus || Math.abs(volume.value - 0.99) > 0.001)
       throw Error("Volume keyboard adjustment failed");
      tester.keyClick(Qt.Key_Home);
      if (volume.value !== 0) throw Error("Home did not reset the slider");
      const micSlider = tester.findChild(bar, "controls-micSlider");
      micSlider.forceActiveFocus();
      tester.keyClick(Qt.Key_Tab); tester.wait(30);
      const viewport = tester.findChild(bar, "controls-page-viewport");
      const focused = host.Window.window.activeFocusItem;
      const focusedY = focused.mapToItem(viewport, 0, 0).y;
      if (focused === micSlider || (size === 640 && (viewport.contentY <= 0 ||
          focusedY < 0 || focusedY + focused.height > viewport.height + 1)))
       throw Error("Tab must bring the focused control into view");
      tester.keyClick(Qt.Key_Escape); tester.wait(50);
      if (bar.currentMode !== "dashboard") throw Error("Escape must return to dashboard");
      tester.keyClick(Qt.Key_Escape); tester.wait(50);
      if (bar.islandActive) throw Error("Escape must close dashboard");
     }
     WeatherService.dataAvailable = true; WeatherService.currentTemp = 18;
     if (!IslandTimers.start(2)) throw Error("Could not start compact timer");
     tester.wait(80);
     const clock = tester.findChild(bar, "bar-clock");
     const timer = tester.findChild(bar, "bar-timer");
     const weather = tester.findChild(bar, "bar-weather");
     if (clock.clockValue !== bar.formattedTime || !timer.visible || !weather.visible ||
         weather.text !== "18°" || timer.width <= 0 || timer.x < weather.x + weather.width)
      throw Error("Clock, weather and countdown must remain visible side by side");
     timer.clicked(); tester.wait(60);
     if (bar.currentMode !== "timer") throw Error("Countdown must open timers");
     bar.collapse(); tester.wait(60); weather.clicked(); tester.wait(60);
     if (bar.currentMode !== "weather") throw Error("Temperature must open the forecast");
     IslandTimers.cancel(IslandTimers.entries[0].id);
     bar.destroy(); tester.wait(50);
    }
    console.log("MERGED BAR PASSED"); Qt.quit();
   } catch(e) { console.error(e); Qt.exit(1); }
  } }
 }
}'''

MOTION_HARNESS = '''import QtQuick
import QtTest
import Quickshell
import qs.config
import qs.modules.bar.layouts
ShellRoot {
 FloatingWindow {
  visible: true; implicitWidth: 1920; implicitHeight: 1200
  Item { id: host; width: 1920; height: 1200 }
  TestCase { id: tester; when: false }
  Timer { interval: 600; running: true; onTriggered: {
   try {
    Config.animDuration = 400;
    Config.bar.pinned = true;
    const component = Qt.createComponent('modules/bar/layouts/IslandBar.qml');
    if (component.status !== Component.Ready) throw Error(component.errorString());
    const bar = component.createObject(host, {screen: Quickshell.screens[0]});
    tester.wait(100);
    const body = tester.findChild(bar, 'typing-island-container');
    for (const name of ['bar-divider-volume-mic', 'bar-divider-mic-battery']) {
     const divider = tester.findChild(bar, name);
     if (divider) throw Error('Unexpected separator between meters: ' + name);
    }
    const devices = tester.findChild(bar, 'island-lazy-devices');
    const wifi = tester.findChild(bar, 'island-lazy-wifi');
    const compactWidth = body.width;
    bar.expand('mic');
    if (body.width !== compactWidth || body.y !== 0)
     throw Error('The shelf must open from the compact bar');
    tester.tryVerify(() => devices.item && devices.item.opacity > 0 && devices.item.opacity < 1, 250);
    tester.tryVerify(() => body.width > compactWidth && body.width < bar.targetWidth &&
       body.height > bar.islandHeight && body.height < bar.targetHeight, 250);
    if (body.y !== 0 || Math.abs(body.x + body.width / 2 - host.width / 2) > 1)
     throw Error('The shelf must stay anchored while expanding');
    tester.tryCompare(body, 'height', bar.targetHeight);
    tester.tryCompare(body, 'width', bar.targetWidth);
    if (body.y !== 0 || bar.barHitbox.y !== 0 || bar.barHitbox.height !== body.height)
     throw Error('The open shelf and its hitbox must stay at the top edge');
    const deviceMenu = devices.item;
    for (const shortcut of ['sound', 'battery']) {
     bar.expand(shortcut); tester.wait(40);
     if (devices.item !== deviceMenu || bar.currentMode !== 'devices' || deviceMenu.opacity !== 1)
      throw Error('Legacy shortcuts must open the same Controls page');
    }
    bar.expand('wifi'); tester.wait(60);
    if (!devices.item || devices.item.enabled || devices.item.opacity <= 0 || devices.item.opacity >= 1)
     throw Error('Outgoing panel must crossfade with input disabled');
    if (!wifi.item || !wifi.item.enabled || wifi.item.opacity <= 0 || wifi.item.opacity >= 1)
     throw Error('Incoming panel must overlap outgoing fade');
    bar.expand('battery'); tester.wait(500);
    if (wifi.active || devices.item !== deviceMenu || devices.item.opacity !== 1)
     throw Error('Rapid switching must release old loaders and settle on the Controls page');
    bar.collapse(); tester.wait(60);
    if (bar.revealProgress <= 0 || bar.revealProgress >= 1)
     throw Error('Closing silhouette must animate');
    Config.animDuration = 0; tester.wait(100);
    if (bar.revealProgress !== 0 || bar.fadingModes.length || devices.active || wifi.active)
     throw Error('Reduced motion must release outgoing menus immediately');
    bar.expand('mic'); tester.wait(40);
    if (bar.revealProgress !== 1 || !devices.item || devices.item.opacity !== 1 ||
        body.y !== 0 || body.width !== bar.targetWidth || body.height !== bar.targetHeight)
     throw Error('Reduced motion must settle directly');
    bar.collapse(); tester.wait(40);
    if (bar.revealProgress !== 0 || devices.active)
     throw Error('Reduced motion close must settle directly');
    console.log('MERGED BAR PASSED'); Qt.quit();
   } catch(e) { console.error(e); Qt.exit(1); }
  } }
 }
}
'''

class MergedBarTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which('qs'), 'Quickshell required')
    def test_resource_dial_sorting(self):
        self.run_harness('''import QtQuick
import QtTest
import Quickshell
import qs.modules.bar.island
ShellRoot {
 FloatingWindow {
  visible: true; implicitWidth: 520; implicitHeight: 600
  CompactResources { id: panel; anchors.fill: parent }
  TestCase { id: tester; when: false }
  Timer { interval: 300; running: true; onTriggered: {
   try {
    panel.stats.processes = [
     {pid: 10, name: "Alpha", cpu: 9, ram: 2, disk: 1024, swap: null},
     {pid: 20, name: "Beta", cpu: 1, ram: 8, disk: null, swap: 0},
     {pid: 30, name: "Gamma", cpu: 2, ram: 4, disk: 0, swap: 1}];
    panel.stats.temperatures = [{id: "a", name: "Chip A", temp: 40}, {id: "b", name: "Chip B", temp: 55}];
    function order(names) {
     const actual = panel.matches.map(r => r.name).join(",");
     if (actual !== names) throw Error(panel.sortMetric + ": expected " + names + ", got " + actual);
    }
    function click(metric) { tester.mouseClick(tester.findChild(panel, "sort-" + metric)); }
    order("Alpha,Gamma,Beta"); click("cpu"); order("Beta,Gamma,Alpha");
    click("ram"); order("Beta,Gamma,Alpha"); click("ram"); order("Alpha,Gamma,Beta");
    panel.stats.diskUsage = {"/": 75}; panel.stats.diskUsed = {"/": 3072}; panel.stats.diskTotal = {"/": 4096};
    panel.stats.swapTotal = 4; panel.stats.swapUsed = 1;
    const disk = tester.findChild(panel, "sort-disk");
    const swap = tester.findChild(panel, "sort-swap").contentItem;
    if (disk.fraction !== 0.75 || disk.reading !== "3.0K/4.0K" || swap.fraction !== 0.25 || swap.reading !== "1.0K/4.0K")
     throw Error("Incorrect disk dial or swap bar capacity");
    panel.stats.swapTotal = 0; panel.stats.swapUsed = 0;
    if (swap.fraction !== 0 || swap.reading !== "0B/0B") throw Error("Unexpected disabled swap reading");
    click("disk"); order("Alpha,Gamma,Beta"); click("disk"); order("Gamma,Alpha,Beta");
    click("swap"); order("Gamma,Beta,Alpha"); click("swap"); order("Beta,Gamma,Alpha");
    const filter = tester.findChild(panel, "resource-filter");
    filter.text = "30"; order("Gamma"); filter.text = "";
    click("temp"); order("Chip B,Chip A"); click("temp"); order("Chip A,Chip B");
    filter.text = "chip b"; order("Chip B"); filter.text = "";
    panel.stats.temperatures = [{id: "b", name: "Chip B", temp: 5}, {id: "a", name: "Chip A", temp: 40}];
    order("Chip B,Chip A"); click("cpu"); order("Alpha,Gamma,Beta");
    const results = tester.findChild(panel, "resource-results");
    const processes = Array.from({length: 60}, (_, i) => ({
     pid: i + 100, name: "Process " + i, cpu: 60 - i, ram: 1024
    }));
    panel.stats.processes = processes;
    tester.tryCompare(results, "count", 60);
    results.forceLayout();
    tester.mouseWheel(results, results.width / 2, results.height / 2, 0, -120);
    tester.tryVerify(() => results.contentY > 0 && !results.moving);
    const offset = results.contentY;
    panel.stats.processes = processes.slice(1).concat([
     {pid: 999, name: "New process", cpu: 0, ram: 1024},
     {pid: 1000, name: "Another process", cpu: 0, ram: 1024}
    ]);
    tester.tryCompare(results, "count", 61);
    tester.wait(50);
    if (results.contentY !== offset) throw Error("Scroll offset changed from " + offset + " to " + results.contentY);
    click("ram");
    tester.tryVerify(() => results.atYBeginning);
    tester.tryVerify(() => results.itemAtIndex(0)?.entry.name === "Process 1");
    console.log("MERGED BAR PASSED"); Qt.quit();
   } catch (error) { console.error(error); Qt.exit(1); }
  } }
 }
}''')

    @unittest.skipUnless(shutil.which('qs'), 'Quickshell required')
    def test_merged_layout_and_panels(self):
        self.run_harness(HARNESS)

    @unittest.skipUnless(shutil.which('qs'), 'Quickshell required')
    def test_metropolis_finish_tracks_bar_expansion(self):
        harness = HARNESS.replace(
            "Config.animDuration = 0;",
            'tester.tryVerify(() => Config.themeReady); '
            'tester.compare(Config.theme.shellStyle, "metropolis"); Config.animDuration = 0;')
        harness = harness.replace(
            'const body = tester.findChild(bar, "typing-island-container");',
            """function findCompactFinish(node) {
       if (node.objectName === "wallpaper-theme-canvas" && node.barSurface) return node;
       for (const child of node.children || []) {
        const result = findCompactFinish(child);
        if (result) return result;
       }
       return null;
      }
      const finish = findCompactFinish(bar);
      if (!finish) throw Error("Missing collapsed city finish");
      const body = tester.findChild(bar, "typing-island-container");""")
        harness = harness.replace(
            "if (lazy && (!lazy.active || !lazy.item))",
            'if (finish.barSurface) throw Error("Expanded panel retained compact city finish"); '
            'if (lazy && (!lazy.active || !lazy.item))')
        harness = harness.replace(
            "bar.collapse(); tester.wait(50);",
            'bar.collapse(); tester.wait(50); '
            'if (!finish.barSurface) throw Error("Collapsed bar lost city finish");')
        self.run_harness(harness, style="metropolis")

    @unittest.skipUnless(shutil.which('qs'), 'Quickshell required')
    def test_menu_crossfade_interruptions_and_reduced_motion(self):
        self.run_harness(MOTION_HARNESS)

    @unittest.skipUnless(shutil.which('qs'), 'Quickshell required')
    def test_timer_and_agenda(self):
        self.run_harness('''import QtQuick
import QtTest
import Quickshell
import qs.modules.services
ShellRoot {
 TestCase { id: tester; when: false }
 Timer { interval: 200; running: true; onTriggered: {
  try {
   tester.tryVerify(() => StateService.initialized);
   if (IslandTimers.start(0) || !IslandTimers.start(8) || !IslandTimers.start(2))
    throw Error("Timer duration validation failed");
   if (IslandTimers.entries.length !== 2 || IslandTimers.entries[0].minutes !== 2 ||
       IslandTimers.remaining(IslandTimers.entries[0].end) !== "2:00")
    throw Error("Countdown order or formatting failed");
   IslandTimers.cancel(IslandTimers.entries[0].id);
   if (StateService.get("islandTimers", []).length !== 1)
    throw Error("Cancelled countdown was not saved");
   IslandTimers.entries = [{id: 3, end: Date.now(), minutes: 1}, IslandTimers.entries[0]];
   tester.tryVerify(() => IslandTimers.entries.length === 1);
   if (!Notifications.list.some(n => n.summary === "1 min timer finished"))
    throw Error("Missing timer alert");
   if (!CalendarAgenda.add("Panel test", new Date(Date.now() + 500)))
    throw Error("Future event rejected");
   tester.tryVerify(() => Notifications.list.some(n => n.summary === "Panel test"));
   console.log("MERGED BAR PASSED"); Qt.quit();
  } catch(e) { console.error(e); Qt.exit(1); }
 } }
}''')

    def run_harness(self, harness, *, style=None):
        with tempfile.TemporaryDirectory(prefix='enclosure-merged-bar-') as directory:
            root = Path(directory)
            for name in ('modules', 'config', 'assets'):
                (root / name).symlink_to(APP / name)
            for path in APP.iterdir():
                if path.suffix in ('.qml', '.js') and path.name != 'shell.qml':
                    (root / path.name).symlink_to(path)
            (root / 'shell.qml').write_text(harness)
            (root / 'runtime').mkdir(mode=0o700)
            env = dict(os.environ, HOME=directory, XDG_RUNTIME_DIR=str(root/'runtime'),
                       QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software', QT_QPA_PLATFORMTHEME='basic')
            for key in ('DISPLAY', 'WAYLAND_DISPLAY', 'DBUS_SESSION_BUS_ADDRESS'):
                env.pop(key, None)
            for key in ('XDG_CONFIG_HOME', 'XDG_CACHE_HOME', 'XDG_DATA_HOME', 'XDG_STATE_HOME'):
                env[key] = str(root / key)
            if style:
                config = Path(env['XDG_CONFIG_HOME']) / 'rebos_shell/config'
                config.mkdir(parents=True)
                theme = json.loads((APP / 'assets/presets/rebos_shell Default/theme.json').read_text())
                (config / 'theme.json').write_text(json.dumps(dict(theme, shellStyle=style)))
            result = subprocess.run(['qs', '-p', directory, '--no-color'], env=env,
                                    text=True, capture_output=True, timeout=25)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn('MERGED BAR PASSED', result.stdout + result.stderr)
