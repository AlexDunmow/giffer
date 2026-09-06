import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import St from 'gi://St';

import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PanelMenu from 'resource:///org/gnome/shell/ui/panelMenu.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';

const DESKTOP_ID = 'dev.giffer.giffer.desktop';
const APPLICATION_ID = 'dev.giffer.giffer';
const APPLICATION_PATH = '/dev/giffer/giffer';

export default class GifferExtension extends Extension {
    enable() {
        this._indicator = new PanelMenu.Button(0.0, this.metadata.name, false);
        this._indicator.add_child(new St.Icon({
            icon_name: 'face-smile-symbolic',
            style_class: 'system-status-icon',
        }));

        const openItem = new PopupMenu.PopupMenuItem('Open Giffer');
        openItem.connect('activate', () => this._openGiffer());
        this._indicator.menu.addMenuItem(openItem);

        this._indicator.menu.addMenuItem(
            new PopupMenu.PopupSeparatorMenuItem());
        const quitItem = new PopupMenu.PopupMenuItem('Quit Giffer');
        quitItem.connect('activate', () => this._quitGiffer());
        this._indicator.menu.addMenuItem(quitItem);

        Main.panel.addToStatusArea(this.uuid, this._indicator);
    }

    disable() {
        this._indicator?.destroy();
        this._indicator = null;
    }

    _openGiffer() {
        const app = Gio.DesktopAppInfo.new(DESKTOP_ID);
        if (app === null) {
            Main.notify('Giffer', 'The desktop application is not installed.');
            return;
        }

        try {
            app.launch([], null);
        } catch (error) {
            console.error(`[Giffer] Failed to launch application: ${error}`);
            Main.notify('Giffer', 'The application could not be opened.');
        }
    }

    _quitGiffer() {
        try {
            const connection = Gio.DBus.session;
            const reply = connection.call_sync(
                'org.freedesktop.DBus',
                '/org/freedesktop/DBus',
                'org.freedesktop.DBus',
                'NameHasOwner',
                new GLib.Variant('(s)', [APPLICATION_ID]),
                new GLib.VariantType('(b)'),
                Gio.DBusCallFlags.NONE,
                -1,
                null,
            );
            const [running] = reply.deepUnpack();
            if (!running) {
                Main.notify('Giffer', 'The application is not running.');
                return;
            }

            const actions = Gio.DBusActionGroup.get(
                connection,
                APPLICATION_ID,
                APPLICATION_PATH,
            );
            actions.activate_action('quit', null);
        } catch (error) {
            console.error(`[Giffer] Failed to quit application: ${error}`);
            Main.notify('Giffer', 'The application could not be closed.');
        }
    }
}
