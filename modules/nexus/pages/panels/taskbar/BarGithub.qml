pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import Aether.Config
import Aether.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.bar.components as BarComponents
import qs.modules.nexus.common

PageBase {
    id: root

    property Process readTokenProc: Process {
        id: readTokenProc

        command: ["sh", "-c", "secret-tool lookup service aether-shell account github 2>/dev/null || secret-tool lookup service caelestia-shell account github 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                tokenInput.text = text.trim();
            }
        }
    }

    property Process storeTokenProc: Process {
        id: storeTokenProc

        property string pendingToken: ""

        stdinEnabled: true

        onStarted: {
            write(pendingToken);
            pendingToken = "";
            stdinEnabled = false;
        }

        onExited: root.notifyTokenChanged()
    }

    property Process clearTokenProc: Process {
        id: clearTokenProc

        command: ["sh", "-c", "secret-tool clear service aether-shell account github; secret-tool clear service caelestia-shell account github"]
        onExited: root.notifyTokenChanged()
    }

    function notifyTokenChanged(): void {
        BarComponents.GithubStore.tokenVersion += 1;
    }

    function saveToken(token) {
        if (!token) {
            clearTokenProc.running = true;
        } else {
            storeTokenProc.command = ["secret-tool", "store", "--label=Aether GitHub Token", "service", "aether-shell", "account", "github"];
            storeTokenProc.pendingToken = token;
            storeTokenProc.stdinEnabled = true;
            storeTokenProc.running = true;
        }
    }

    title: Tr.tr("GitHub")
    isSubPage: true

    Component.onCompleted: readTokenProc.running = true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        SectionHeader {
            first: true
            text: Tr.tr("Configuration")
        }

        ToggleRow {
            Layout.fillWidth: true
            first: true
            text: Tr.tr("Component background")
            subtext: Tr.tr("Render a solid background behind the GitHub activity widget")
            configNode: root.targetConfig.bar.github
            propertyName: "background"
            checked: root.targetConfig.bar.github.background
            onToggled: {
                root.targetConfig.bar.github.background = checked;
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: contentRow.implicitHeight + Tokens.padding.medium * 2

            ConnectedRect {
                id: bg

                anchors.fill: parent
                last: true
            }

            RowLayout {
                id: contentRow

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Tokens.padding.largeIncreased
                anchors.rightMargin: Tokens.padding.medium
                spacing: Tokens.spacing.medium

                Column {
                    Layout.fillWidth: true
                    spacing: 0

                    StyledText {
                        text: Tr.tr("Personal Access Token")
                        font: Tokens.font.body.small
                        elide: Text.ElideRight
                    }

                    StyledText {
                        text: Tr.tr("Used to fetch your contribution graph (read:user)")
                        font: Tokens.font.label.small
                        color: Colours.palette.m3outline
                        elide: Text.ElideRight
                    }
                }

                StyledRect {
                    Layout.preferredWidth: 200
                    Layout.preferredHeight: 32
                    radius: Tokens.rounding.small
                    color: Colours.layer(Colours.palette.m3surfaceVariant, 2)

                    StyledTextField {
                        id: tokenInput

                        anchors.fill: parent
                        anchors.leftMargin: Tokens.padding.medium
                        anchors.rightMargin: Tokens.padding.medium
                        verticalAlignment: TextInput.AlignVCenter
                        placeholderText: "ghp_..."
                        echoMode: TextInput.Password
                        passwordCharacter: "•"
                        onAccepted: root.saveToken(text)
                    }
                }

                IconButton {
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    icon: "save"
                    onClicked: root.saveToken(tokenInput.text)
                }

                IconButton {
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    icon: "close"
                    onClicked: {
                        tokenInput.text = "";
                        root.saveToken("");
                    }
                }
            }
        }
    }
}
