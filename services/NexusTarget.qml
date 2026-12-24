pragma Singleton

import QtQuick

// The Nexus instance that last had keyboard focus. Global shortcuts (the mouse's back/forward
// buttons, which Qt only delivers for some button codes) act on it; null while no settings
// window is focused, so pressing those buttons elsewhere does not navigate a background window.
QtObject {
    id: root

    property var state: null

    // Importing qs.modules.nexus eagerly constructs every settings page through its singletons.
    // Keep the import here so the settings UI is compiled on first open rather than at boot.
    property var _windowFactory: null

    function _getWindowFactory(): var {
        if (!root._windowFactory) {
            root._windowFactory = Qt.createQmlObject(`
                import QtQuick
                import qs.modules.nexus

                QtObject {
                    function create(): void {
                        WindowFactory.create();
                    }

                    function openPage(page: int): void {
                        WindowFactory.openPage(page);
                    }

                    function openPageAt(page: int, sub: int, row: string): void {
                        WindowFactory.openPageAt(page, sub, row);
                    }
                }`, root, "NexusTargetFactory.qml");
        }
        return root._windowFactory;
    }

    function createWindow(): void {
        root._getWindowFactory().create();
    }

    function openPage(page: int): void {
        root._getWindowFactory().openPage(page);
    }

    function openPageAt(page: int, sub: int, row: string): void {
        root._getWindowFactory().openPageAt(page, sub, row);
    }
}
