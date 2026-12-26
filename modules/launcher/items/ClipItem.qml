import QtQuick
import Quickshell
import Aether
import Aether.Config
import Aether.I18n
import qs.components
import qs.services
import qs.modules.launcher.services

Item {
    id: root

    required property var modelData
    required property var list

    readonly property bool imageReady: root.modelData?.isImage ? Clipboard.cachedIds[String(root.modelData?.id)] === true : false

    function clicked() {
        if (!root.modelData)
            return;
        root.list.screenState.launcher = false;
        const preview = root.modelData.preview.length > 30 ? root.modelData.preview.slice(0, 30) + "..." : root.modelData.preview;
        Quickshell.execDetached(["sh", "-c", 'cliphist decode "$1" | wl-copy', "sh", String(root.modelData.id)]);
        Toaster.toast(Tr.tr("Copied to clipboard"), preview, "content_paste");
    }

    Component.onCompleted: {
        if (root.modelData?.isImage) {
            Clipboard.ensureImageCached(root.modelData.id);
        }
    }

    implicitHeight: (root.modelData?.isImage ?? false) ? Tokens.sizes.launcher.itemHeight * 2 : Tokens.sizes.launcher.itemHeight

    anchors.left: parent?.left
    anchors.right: parent?.right

    StateLayer {
        radius: Tokens.rounding.large
        onClicked: root.clicked()
    }

    Item {
        anchors.fill: parent
        anchors.leftMargin: Tokens.padding.medium
        anchors.rightMargin: Tokens.padding.medium
        anchors.margins: Tokens.padding.small

        MaterialIcon {
            id: icon

            text: (root.modelData?.isImage ?? false) ? "image" : "content_paste"
            fontStyle: Tokens.font.icon.builders.large.scale(1.3).build()

            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
        }

        Item {
            id: imagePreview

            property string imagePath: (root.modelData?.isImage ?? false) ? Clipboard.getImagePath(root.modelData?.id ?? -1) : ""

            width: (root.modelData?.isImage ?? false) ? 120 : 0
            height: (root.modelData?.isImage ?? false) ? 80 : 0
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: icon.right
            anchors.leftMargin: (root.modelData?.isImage ?? false) ? Tokens.spacing.medium : 0
            visible: root.modelData?.isImage ?? false

            Image {
                anchors.fill: parent
                asynchronous: true
                fillMode: Image.PreserveAspectCrop
                // A clipboard screenshot can be 4K; decode it at the preview size, not at the
                // file's resolution (T69).
                sourceSize: {
                    const dpr = (QsWindow.window as QsWindow)?.devicePixelRatio ?? 1;
                    return Qt.size(imagePreview.width * dpr, imagePreview.height * dpr);
                }
                source: root.imageReady ? "file://" + imagePreview.imagePath : ""
                cache: false
            }
        }

        StyledText {
            anchors.left: icon.right
            anchors.leftMargin: Tokens.spacing.medium
            anchors.right: favIcon.left
            anchors.rightMargin: Tokens.spacing.small
            anchors.verticalCenter: parent.verticalCenter

            text: root.modelData?.preview ?? ""
            font: Tokens.font.body.medium
            elide: Text.ElideRight
            visible: !(root.modelData?.isImage ?? false)
        }

        MouseArea {
            id: favIcon

            width: 32
            height: 32
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            hoverEnabled: true
            onClicked: {
                const clipId = String(root.modelData?.id);
                if (!clipId)
                    return;
                const favClips = GlobalConfig.launcher.favouriteClips ? [...GlobalConfig.launcher.favouriteClips] : [];
                if (favClips.includes(clipId)) {
                    const idx = favClips.indexOf(clipId);
                    if (idx !== -1)
                        favClips.splice(idx, 1);
                } else {
                    favClips.push(clipId);
                }
                GlobalConfig.launcher.favouriteClips = favClips;
            }

            MaterialIcon {
                anchors.centerIn: parent
                text: GlobalConfig.launcher.favouriteClips && GlobalConfig.launcher.favouriteClips.includes(String(root.modelData?.id)) ? "favorite" : "favorite_border"
                fill: GlobalConfig.launcher.favouriteClips && GlobalConfig.launcher.favouriteClips.includes(String(root.modelData?.id)) ? 1 : 0
                color: favIcon.containsMouse ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
            }
        }
    }
}
