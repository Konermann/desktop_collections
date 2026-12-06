import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window

ApplicationWindow {
    id: root
    title: "Desktop Collections Settings"
    width: 940
    height: 720
    minimumWidth: 700
    minimumHeight: 470
    visible: false

    property string collectionId: ""
    property string appId: ""
    readonly property var collections: dc.collections
    readonly property var entries: visible ? dc.apps : []
    readonly property var collection: collections.find(item => item.id === collectionId)
        || collections[0] || ({id: "", name: "", assignments: {}})
    readonly property var app: entries.find(item => item.id === appId) || ({id: "", name: ""})
    readonly property var rule: {
        const refresh = dc.options
        return dc.appRule(app.id)
    }

    function indexOf(choices, id) {
        const index = choices.findIndex(item => item.id === id)
        return Math.max(0, index)
    }

    function desktopChoices(selected, fallback) {
        let items = dc.desktops
        if (fallback)
            items = [{id: "", name: "Use default desktop"}].concat(items)
        if (selected && !items.some(item => item.id === selected))
            items = [{id: selected, name: "Desktop unavailable"}].concat(items)
        return items
    }

    header: ColumnLayout {
        spacing: 0

        Pane {
            Layout.fillWidth: true
            Layout.preferredHeight: 89
            padding: 18
            RowLayout {
                anchors.fill: parent
                ColumnLayout {
                    Layout.fillWidth: true
                    Label {
                        text: "Desktop Collections"
                        font.pixelSize: 24
                        font.weight: Font.DemiBold
                        Accessible.role: Accessible.Heading
                    }
                    Label {
                        Layout.fillWidth: true
                        text: !dc.ready ? "Waiting for KWin on Wayland"
                            : dc.activeName + (dc.outOfSync ? " · Desktops out of sync" : " · Active collection")
                        elide: Text.ElideRight
                    }
                }
                Button {
                    text: "Restore"
                    enabled: dc.ready
                    onClicked: dc.restoreCollection()
                }
                Button {
                    text: "Open switcher"
                    enabled: dc.ready
                    highlighted: true
                    onClicked: dc.showSwitcher()
                }
            }
        }

        TabBar {
            id: tabs
            Layout.fillWidth: true
            TabButton { text: "Collections" }
            TabButton { text: "Applications" }
            TabButton { text: "Switcher" }
            TabButton { text: "Shortcuts" }
            TabButton { text: "Links" }
        }
    }

    footer: ToolBar {
        visible: dc.notice.length > 0
        Label {
            anchors.fill: parent
            anchors.margins: 10
            verticalAlignment: Text.AlignVCenter
            text: dc.notice
            elide: Text.ElideRight
        }
    }

    StackLayout {
        anchors.fill: parent
        anchors.margins: 18
        currentIndex: tabs.currentIndex

        RowLayout {
            spacing: 18
            ColumnLayout {
                Layout.preferredWidth: 232
                Layout.fillHeight: true
                ListView {
                    id: collectionList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    model: root.collections
                    clip: true
                    ScrollBar.vertical: ScrollBar {}
                    delegate: ItemDelegate {
                        required property var modelData
                        width: ListView.view.width
                        text: modelData.name + (modelData.active ? "  •" : "")
                        highlighted: modelData.id === root.collection.id
                        onClicked: root.collectionId = modelData.id
                    }
                }
                RowLayout {
                    Button { text: "Add collection"; onClicked: dc.addCollection() }
                    Button {
                        text: "↑"
                        Accessible.name: "Move collection up"
                        enabled: root.collections.length > 1
                        onClicked: dc.reorderCollection(root.collection.id, -1)
                    }
                    Button {
                        text: "↓"
                        Accessible.name: "Move collection down"
                        enabled: root.collections.length > 1
                        onClicked: dc.reorderCollection(root.collection.id, 1)
                    }
                }
            }

            ScrollView {
                Layout.fillHeight: true
                Layout.fillWidth: true
                contentWidth: availableWidth
                clip: true

                ColumnLayout {
                    width: parent.width
                    spacing: 11
                    Label {
                        text: "Collection assignment"
                        font.pixelSize: 19
                        font.weight: Font.DemiBold
                    }
                    Label { text: "Name" }
                    TextField {
                        id: collectionName
                        Layout.fillWidth: true
                        text: root.collection.name
                        maximumLength: 80
                        onEditingFinished: dc.editCollection(root.collection.id, "name", text)
                    }
                    Label { text: "Default desktop" }
                    ComboBox {
                        id: defaultDesktop
                        Layout.fillWidth: true
                        model: root.desktopChoices(root.collection.desktop, false)
                        textRole: "name"
                        valueRole: "id"
                        currentIndex: root.indexOf(model, root.collection.desktop)
                        onActivated: dc.editCollection(root.collection.id, "desktop", currentValue)
                    }
                    Label { text: "Switcher display" }
                    ComboBox {
                        id: display
                        Layout.fillWidth: true
                        model: [{id: "", name: "Focused window’s display"}].concat(dc.outputs)
                        textRole: "name"
                        valueRole: "id"
                        currentIndex: root.indexOf(model, root.collection.output)
                        onActivated: dc.editCollection(root.collection.id, "output", currentValue)
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: dc.independentOutputs
                            ? "KWin uses a separate active desktop on each display."
                            : "KWin switches all outputs to the same virtual desktop."
                    }
                    Repeater {
                        model: dc.outputs
                        delegate: RowLayout {
                            required property var modelData
                            visible: dc.independentOutputs
                            Layout.fillWidth: true
                            readonly property string desktop: root.collection.assignments[modelData.id] || ""
                            Label {
                                Layout.fillWidth: true
                                text: modelData.name + " · " + modelData.desktop
                                elide: Text.ElideRight
                            }
                            ComboBox {
                                Layout.preferredWidth: 206
                                Accessible.name: "Desktop on " + parent.modelData.name
                                model: root.desktopChoices(parent.desktop, true)
                                valueRole: "id"
                                textRole: "name"
                                currentIndex: root.indexOf(model, parent.desktop)
                                onActivated: dc.setOutputDesktop(root.collection.id, parent.modelData.id, currentValue)
                            }
                        }
                    }
                    RowLayout {
                        Button {
                            text: "Switch to collection"
                            enabled: root.collection.id !== "" && dc.ready
                            onClicked: dc.applyCollection(root.collection.id)
                        }
                        Button {
                            text: "Remove collection"
                            enabled: root.collections.length > 1
                            onClicked: removeDialog.open()
                        }
                    }
                }
            }
        }

        RowLayout {
            spacing: 18
            ColumnLayout {
                Layout.preferredWidth: 245
                Layout.fillHeight: true
                TextField {
                    id: filter
                    Layout.fillWidth: true
                    placeholderText: "Find an application"
                    Accessible.name: placeholderText
                }
                ListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    ScrollBar.vertical: ScrollBar {}
                    model: root.entries.filter(entry => entry.name.toLowerCase().includes(filter.text.toLowerCase())
                        || entry.id.toLowerCase().includes(filter.text.toLowerCase()))
                    delegate: ItemDelegate {
                        required property var modelData
                        width: ListView.view.width
                        text: modelData.name
                        icon.source: "image://appicon/" + encodeURIComponent(modelData.icon || "application-x-executable")
                        highlighted: modelData.id === root.appId
                        onClicked: root.appId = modelData.id
                    }
                }
            }

            ScrollView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: availableWidth
                clip: true
                ColumnLayout {
                    width: parent.width
                    spacing: 7
                    Label {
                        Layout.fillWidth: true
                        text: root.app.name || "Select an application"
                        font.pixelSize: 20
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Label {
                        Layout.fillWidth: true
                        visible: root.app.id !== ""
                        text: root.app.id
                        elide: Text.ElideMiddle
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: root.app.id !== ""
                        enabled: root.rule.editable
                        spacing: 6
                        TextField {
                            Layout.fillWidth: true
                            text: root.rule.name
                            placeholderText: "Display name override"
                            Accessible.name: placeholderText
                            maximumLength: 100
                            onEditingFinished: dc.editApp(root.app.id, "name", text)
                        }
                        TextField {
                            Layout.fillWidth: true
                            visible: root.app.launchable === true
                            text: root.rule.match
                            placeholderText: "Window app ID or StartupWMClass override"
                            Accessible.name: placeholderText
                            onEditingFinished: dc.editApp(root.app.id, "match", text)
                        }
                        Label { text: "Collection membership"; font.weight: Font.DemiBold }
                        Flow {
                            Layout.fillWidth: true
                            Layout.preferredHeight: implicitHeight
                            spacing: 2
                            Repeater {
                                model: root.collections
                                CheckBox {
                                    required property var modelData
                                    text: modelData.name
                                    checked: root.rule.collections.includes(modelData.id)
                                    onToggled: dc.assignApp(root.app.id, modelData.id, checked)
                                }
                            }
                        }
                        CheckBox { text: "Quick Access"; checked: root.rule.quick; onToggled: dc.editApp(root.app.id, "quick", checked) }
                        CheckBox { text: "Search Only"; checked: root.rule.searchOnly; onToggled: dc.editApp(root.app.id, "searchOnly", checked) }
                        CheckBox { text: "Hide from switcher"; checked: root.rule.blocked; onToggled: dc.editApp(root.app.id, "blocked", checked) }
                        CheckBox {
                            text: "Window per Collection"
                            checked: root.rule.perCollection
                            onToggled: dc.editApp(root.app.id, "perCollection", checked)
                        }
                        ComboBox {
                            Layout.fillWidth: true
                            visible: root.rule.perCollection
                            Accessible.name: "New Window action"
                            model: root.rule.actions
                            valueRole: "id"
                            textRole: "name"
                            currentIndex: root.indexOf(model, root.rule.newWindowAction)
                            onActivated: dc.editApp(root.app.id, "newWindowAction", currentValue)
                        }
                        CheckBox {
                            text: "Show open windows across all collections"
                            checked: root.rule.allDesktops
                            onToggled: dc.editApp(root.app.id, "allDesktops", checked)
                        }
                        RowLayout {
                            Label { text: "Local selections: " + root.rule.usage }
                            Button {
                                text: "Clear this app’s activity"
                                enabled: root.rule.usage > 0
                                onClicked: dc.clearUsage(root.app.id)
                            }
                        }
                    }
                }
            }
        }

        ScrollView {
            contentWidth: availableWidth
            clip: true
            ColumnLayout {
                width: parent.width
                spacing: 8

                Label { text: "Quick Access display" }
                ComboBox {
                    id: quickMode
                    model: ["Hide Quick Access", "Merge into collection rows", "Separate top row"]
                    currentIndex: dc.options.quickMode
                    onActivated: dc.setOption("quickMode", currentIndex)
                }
                CheckBox { text: "Show individual windows"; checked: dc.options.groupWindows; onToggled: dc.setOption("groupWindows", checked) }
                CheckBox { text: "Search all collections"; checked: dc.options.searchAll; onToggled: dc.setOption("searchAll", checked) }
                CheckBox {
                    text: "Switch desktops while browsing rows"
                    checked: dc.options.applyWhileBrowsing
                    onToggled: dc.setOption("applyWhileBrowsing", checked)
                }
                CheckBox {
                    text: "Reopen via the launcher when a New Window action is unavailable"
                    checked: dc.options.reopen
                    onToggled: dc.setOption("reopen", checked)
                }
                CheckBox {
                    text: "Mark duplicates shared with Quick Access"
                    checked: dc.options.connectDuplicates
                    onToggled: dc.setOption("connectDuplicates", checked)
                }
                CheckBox { text: "Fit icons to available space"; checked: dc.options.fit; onToggled: dc.setOption("fit", checked) }
                RowLayout {
                    enabled: dc.options.fit
                    Label { text: "Icon size range" }
                    SpinBox {
                        id: minimumIcon
                        from: 20; to: Math.min(64, dc.options.iconMax)
                        value: dc.options.iconMin
                        Accessible.name: "Minimum icon size"
                        onValueModified: dc.setOption("iconMin", value)
                    }
                    SpinBox {
                        from: dc.options.iconMin; to: 80
                        value: dc.options.iconMax
                        Accessible.name: "Maximum icon size"
                        onValueModified: dc.setOption("iconMax", value)
                    }
                }
                CheckBox { text: "Record local activity"; checked: dc.options.track; onToggled: dc.setOption("track", checked) }
                CheckBox {
                    text: "Adapt icon size to use"
                    checked: dc.options.adaptive
                    enabled: dc.options.track
                    onToggled: dc.setOption("adaptive", checked)
                }
                RowLayout {
                    enabled: dc.options.track && dc.options.adaptive
                    Label { text: "Usage size range (%)" }
                    SpinBox {
                        id: minimumPercent
                        from: 55; to: 100
                        value: Math.round(dc.options.usageMin * 100)
                        Accessible.name: "Minimum usage size"
                        onValueModified: dc.setOption("usageMin", value / 100)
                    }
                    SpinBox {
                        from: 100; to: 150
                        value: Math.round(dc.options.usageMax * 100)
                        Accessible.name: "Maximum usage size"
                        onValueModified: dc.setOption("usageMax", value / 100)
                    }
                }
                Button { text: "Clear all activity"; onClicked: clearDialog.open() }
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.WrapAnywhere
                    text: dc.configPath
                    font.pixelSize: 12
                }
            }
        }

        ScrollView {
            contentWidth: availableWidth
            clip: true
            ColumnLayout {
                width: parent.width
                spacing: 9

                Switch {
                    text: "Enable KDE global shortcuts"
                    checked: dc.options.shortcutsEnabled
                    onToggled: dc.enableShortcuts(checked)
                }
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: "Use one modified key such as Ctrl+Meta+Tab. An empty field disables that action."
                }
                Repeater {
                    model: dc.shortcutFields
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        Label { Layout.fillWidth: true; text: modelData.label }
                        TextField {
                            id: binding
                            Layout.preferredWidth: 180
                            text: modelData.key
                            maximumLength: 64
                            Accessible.name: modelData.label
                            onEditingFinished: {
                                if (text !== modelData.key)
                                    dc.changeShortcut(modelData.id, text)
                            }
                        }
                        Label {
                            Layout.preferredWidth: 86
                            text: modelData.assigned ? "Registered" : modelData.key === "" ? "Disabled" : "Unavailable"
                            visible: dc.options.shortcutsEnabled
                        }
                    }
                }
            }
        }

        ScrollView {
            contentWidth: availableWidth
            clip: true
            ColumnLayout {
                width: parent.width
                spacing: 10

                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: "Use the per-user setup command to enable or restore link handlers."
                }
                ComboBox {
                    id: linkCollection
                    Layout.fillWidth: true
                    model: root.collections
                    textRole: "name"
                    valueRole: "id"
                    currentIndex: root.indexOf(model, root.collection.id)
                    onActivated: root.collectionId = currentValue
                    Accessible.name: "Routing collection"
                }
                Label { text: "Browser override" }
                ComboBox {
                    id: browser
                    Layout.fillWidth: true
                    model: [{id: "", name: "Automatic"}].concat(root.entries.filter(entry => entry.browser))
                    textRole: "name"
                    valueRole: "id"
                    currentIndex: root.indexOf(model, root.collection.browser)
                    onActivated: dc.editCollection(root.collection.id, "browser", currentValue)
                }
                Label { text: "Editor override" }
                ComboBox {
                    id: editor
                    Layout.fillWidth: true
                    model: [{id: "", name: "Automatic"}].concat(root.entries.filter(entry => entry.editor))
                    textRole: "name"
                    valueRole: "id"
                    currentIndex: root.indexOf(model, root.collection.editor)
                    onActivated: dc.editCollection(root.collection.id, "editor", currentValue)
                }
                Label { text: "Preferred browser family" }
                ComboBox {
                    id: family
                    model: ["any", "firefox", "chromium", "chrome", "brave", "vivaldi", "opera", "edge", "other"]
                    currentIndex: Math.max(0, model.indexOf(dc.options.browserFamily))
                    onActivated: dc.setOption("browserFamily", currentText)
                }
                CheckBox {
                    text: "Fall back to another assigned browser"
                    checked: dc.options.browserFallback
                    onToggled: dc.setOption("browserFallback", checked)
                }
                CheckBox {
                    text: "Sanitize incoming application and editor links"
                    checked: dc.options.sanitize
                    onToggled: dc.setOption("sanitize", checked)
                }
                Label { text: "Allowed application links"; font.weight: Font.DemiBold }
                RowLayout {
                    ComboBox {
                        id: linkTarget
                        Layout.fillWidth: true
                        model: root.entries.filter(entry => entry.launchable)
                        textRole: "name"
                        valueRole: "id"
                        Accessible.name: "Application link target"
                    }
                    Button {
                        text: "Allow application"
                        enabled: linkTarget.currentIndex >= 0
                        onClicked: dc.addLink(linkTarget.currentValue)
                    }
                }
                Repeater {
                    model: dc.appLinks
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        Label { Layout.fillWidth: true; text: modelData.name; elide: Text.ElideRight }
                        Button { text: "Copy link"; onClicked: dc.copyLink(modelData.id) }
                        Button { text: "Remove"; onClicked: dc.removeLink(modelData.id) }
                    }
                }
            }
        }
    }

    Dialog {
        id: removeDialog
        parent: Overlay.overlay
        anchors.centerIn: parent
        title: "Remove collection"
        standardButtons: Dialog.Ok | Dialog.Cancel
        Label { text: "Remove “" + root.collection.name + "” and its app assignments?" }
        onAccepted: dc.removeCollection(root.collection.id)
    }
    Dialog {
        id: clearDialog
        parent: Overlay.overlay
        anchors.centerIn: parent
        title: "Clear activity"
        standardButtons: Dialog.Ok | Dialog.Cancel
        Label { text: "Clear all local app-selection counts?" }
        onAccepted: dc.clearUsage("")
    }
}
