import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window

Window {
    id: root
    objectName: "collectionSwitcher"
    visible: false
    color: "transparent"
    title: "Desktop Collections"
    flags: Qt.FramelessWindowHint

    readonly property color ink: "#f0f4fc"
    readonly property color muted: "#a7b6cc"
    readonly property color accent: "#9bd0fb"
    readonly property bool compact: width < 720
    readonly property var choice: dc.selection

    component SwitchAction: Button {
        id: action
        contentItem: Label {
            text: action.text
            color: root.accent
            font.pixelSize: 12
            font.weight: Font.DemiBold
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle {
            radius: 8
            color: action.hovered ? "#335375" : "#233750"
            border.color: action.visualFocus ? root.accent : "#466282"
        }
    }

    Rectangle {
        anchors.fill: parent
        color: "#70080e18"
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: dc.cancel(true)
        }
    }

    Rectangle {
        id: panel
        objectName: "switcherPanel"
        anchors.centerIn: parent
        width: Math.min(1016, root.width - (root.compact ? 24 : 80))
        height: Math.min(contents.implicitHeight + 40, root.height - 32)
        radius: 22
        color: "#141d2a"
        border.width: 1
        border.color: "#455777"
        clip: true
        Accessible.role: Accessible.Pane
        Accessible.name: "Desktop Collections switcher"

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
        }

        Flickable {
            id: scroll
            anchors.fill: parent
            anchors.margins: root.compact ? 14 : 20
            contentHeight: contents.implicitHeight
            interactive: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            ColumnLayout {
                id: contents
                width: scroll.width
                spacing: 11

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 14
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Label {
                            Layout.fillWidth: true
                            color: root.ink
                            text: dc.activeName
                            elide: Text.ElideRight
                            font.pixelSize: root.compact ? 23 : 29
                            font.weight: Font.DemiBold
                            Accessible.role: Accessible.Heading
                        }
                        Label {
                            Layout.fillWidth: true
                            color: root.muted
                            text: dc.outOfSync ? "Collection desktops need restoring" : "Active collection"
                            elide: Text.ElideRight
                            font.pixelSize: 12
                        }
                    }

                    Rectangle {
                        Layout.preferredWidth: Math.min(root.compact ? 170 : 286, contents.width * 0.43)
                        Layout.preferredHeight: 40
                        color: "#0f1723"
                        border.color: dc.query.length > 0 ? "#70afd6" : "#374763"
                        radius: 9

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 11
                            anchors.rightMargin: 11
                            spacing: 7

                            Label {
                                color: root.accent
                                text: "⌕"
                                font.pixelSize: 24
                                Accessible.ignored: true
                            }
                            Label {
                                Layout.fillWidth: true
                                color: dc.query.length > 0 ? root.ink : root.muted
                                text: dc.query.length > 0 ? dc.query : "Type to search"
                                elide: Text.ElideRight
                                Accessible.name: dc.query.length > 0 ? "Search: " + dc.query : "Type to search"
                            }
                        }
                    }
                }

                Repeater {
                    model: dc.rows

                    delegate: Rectangle {
                        id: group
                        required property var modelData
                        readonly property var info: modelData
                        readonly property bool current: info.id === dc.selectedRow
                        readonly property int tileHeight: current ? 101 : 71
                        readonly property int tileWidth: Math.max(root.compact ? 71 : 93,
                            Math.min(current ? 114 : 97, (strip.width - 6) / Math.max(1, info.items.length)))

                        Layout.fillWidth: true
                        Layout.preferredHeight: tileHeight + 16
                        radius: 12
                        color: current ? "#25364d" : info.quick ? "#1d2a3c" : "#192535"
                        border.color: current ? "#597ca5" : "#31415a"
                        opacity: current || info.quick ? 1 : 0.9

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: root.compact ? 8 : 13
                            anchors.rightMargin: 7
                            anchors.topMargin: 8
                            anchors.bottomMargin: 8
                            spacing: root.compact ? 6 : 12

                            Button {
                                id: rowButton
                                Layout.preferredWidth: root.compact ? 78 : 130
                                Layout.fillHeight: true
                                flat: true
                                text: group.info.label
                                Accessible.name: group.info.label + (group.current ? ", selected row" : "")
                                onClicked: dc.chooseRow(group.info.id)
                                contentItem: ColumnLayout {
                                    spacing: 3
                                    Label {
                                        Layout.fillWidth: true
                                        text: rowButton.text
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                        color: group.current ? root.ink : root.muted
                                        font.weight: Font.DemiBold
                                        font.pixelSize: group.current ? 15 : 12
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        visible: group.current || group.info.quick
                                        text: group.info.quick ? "Alt" : String(group.info.items.length) + " items"
                                        color: root.accent
                                        font.pixelSize: 11
                                        Accessible.ignored: true
                                    }
                                }
                                background: Rectangle {
                                    radius: 7
                                    color: rowButton.hovered ? "#374e6b" : "transparent"
                                }
                            }

                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                ListView {
                                    id: strip
                                    anchors.fill: parent
                                    orientation: ListView.Horizontal
                                    spacing: 5
                                    clip: true
                                    reuseItems: true
                                    boundsBehavior: Flickable.StopAtBounds
                                    model: group.info.items
                                    interactive: contentWidth > width

                                    Connections {
                                        target: dc
                                        function onSelectionChanged() {
                                            if (group.current && dc.selectedIndex >= 0)
                                                strip.positionViewAtIndex(dc.selectedIndex, ListView.Contain)
                                        }
                                    }
                                    onCountChanged: {
                                        if (group.current && dc.selectedIndex >= 0)
                                            positionViewAtIndex(dc.selectedIndex, ListView.Contain)
                                    }

                                    delegate: Rectangle {
                                        id: tile
                                        required property var modelData
                                        required property int index
                                        readonly property var entry: modelData
                                        readonly property bool picked: group.current && entry.key === root.choice.key
                                        readonly property int suggestedSize: dc.options.fit
                                            ? Math.max(dc.options.iconMin, Math.min(dc.options.iconMax, group.tileWidth - 28))
                                            : 42
                                        readonly property int iconSize: Math.min(group.current ? 63 : 37,
                                            Math.round(suggestedSize * entry.scale * (group.current ? 1 : 0.72)))

                                        width: group.tileWidth
                                        height: group.tileHeight
                                        radius: 9
                                        color: picked ? "#365574" : group.current ? "#293d54" : "#202f43"
                                        border.color: picked ? "#a4dbff" : "transparent"
                                        border.width: picked ? 2 : 1
                                        Accessible.role: Accessible.Button
                                        Accessible.name: entry.name + (entry.title ? ", " + entry.title : "") + ", " + entry.location
                                        Accessible.focusable: true
                                        Accessible.focused: picked
                                        Accessible.onPressAction: dc.pick(group.info.id, entry.token, true)

                                        Label {
                                            anchors.left: parent.left
                                            anchors.top: parent.top
                                            anchors.margins: 7
                                            visible: group.current && tile.index < 10
                                            text: String((tile.index + 1) % 10)
                                            color: tile.picked ? root.ink : root.muted
                                            font.pixelSize: 10
                                            Accessible.ignored: true
                                        }
                                        Rectangle {
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.margins: 8
                                            width: 6
                                            height: 6
                                            radius: 3
                                            visible: tile.entry.running
                                            color: tile.entry.local ? "#78d9b3" : "#ecc28b"
                                            Accessible.ignored: true
                                        }

                                        Column {
                                            width: parent.width - 10
                                            anchors.centerIn: parent
                                            spacing: group.current ? 4 : 3
                                            Image {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                width: tile.iconSize
                                                height: width
                                                sourceSize.width: 96
                                                sourceSize.height: 96
                                                source: "image://appicon/" + encodeURIComponent(tile.entry.icon)
                                                opacity: tile.entry.running || tile.picked ? 1 : 0.75
                                            }
                                            Label {
                                                width: parent.width
                                                horizontalAlignment: Text.AlignHCenter
                                                text: tile.entry.name
                                                color: root.ink
                                                elide: Text.ElideRight
                                                font.pixelSize: group.current ? 12 : 10
                                                font.weight: tile.picked ? Font.DemiBold : Font.Normal
                                            }
                                            Rectangle {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                visible: tile.entry.quick && !group.info.quick
                                                width: 18
                                                height: 2
                                                radius: 1
                                                color: root.accent
                                                Accessible.ignored: true
                                            }
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onPositionChanged: dc.hover(group.info.id, tile.entry.token)
                                            onClicked: dc.pick(group.info.id, tile.entry.token, true)
                                        }
                                    }
                                }
                                Label {
                                    anchors.centerIn: parent
                                    visible: strip.count === 0
                                    text: group.current && dc.query.length > 0 ? "No matching apps" : "No apps assigned"
                                    color: root.muted
                                }
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 46
                    spacing: 8
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Label {
                            Layout.fillWidth: true
                            text: root.choice.title || root.choice.name || "Choose an app"
                            color: root.ink
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Label {
                            Layout.fillWidth: true
                            text: dc.notice || ((root.choice.location || "") +
                                (root.choice.destination && root.choice.destination !== dc.activeName
                                    ? "  →  " + root.choice.destination : "") +
                                (root.choice.assignment ? "  ·  Assigned to " + root.choice.assignment : ""))
                            color: root.muted
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }
                    }
                    SwitchAction {
                        visible: root.choice.canMove === true
                        text: root.choice.pinned ? "Unpin to collection" : "Move to " + (root.choice.suggested || "collection")
                        onClicked: dc.moveSelection()
                        Accessible.name: text + ", Ctrl+M"
                    }
                    SwitchAction {
                        visible: root.choice.canPin === true && !root.compact
                        text: "Pin to All Desktops"
                        onClicked: dc.pinSelection()
                        Accessible.name: text + ", Ctrl+P"
                    }
                }
                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: "#34455f" }
                Label {
                    Layout.fillWidth: true
                    text: root.compact ? "← → Select    ↑ ↓ Collections    Enter Open    Esc Cancel"
                        : "Tab / ⇧ Tab  Select     ↑ ↓  Collections     1–0  Position     Enter  Open     Esc  Cancel"
                    color: root.muted
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
            }
        }
    }
}
