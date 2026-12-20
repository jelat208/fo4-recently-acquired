package {
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.display.MovieClip;
    import flash.display.Sprite;
    import flash.events.Event;
    import flash.events.MouseEvent;
    import flash.geom.Matrix;
    import flash.geom.Point;
    import flash.geom.Rectangle;
    import flash.text.TextField;
    import flash.text.TextFormat;
    import flash.utils.getTimer;
    import flash.utils.getQualifiedClassName;
    import flash.system.ApplicationDomain;

    // This movie owns ALL and NEW on the player side of ordinary transfers.
    // Papyrus supplies pickup history. FallUI still performs each transfer.
    public final class ContainerRecentProbe extends MovieClip {
        private var started:int;
        private var strip:Sprite;
        private var allButton:Sprite;
        private var newButton:Sprite;
        private var hint:TextField;
        private var buttonWidth:Number = 59;
        private var menu:Object;
        private var host:Object;
        private var inventory:ContainerRecentInventory;
        private var requestId:int = int(new Date().time % 2000000000);
        private var requestedAt:int = -1;
        private var lastUpdate:int = 0;
        private var refreshNeeded:Boolean = false;
        private var busyReplies:int = 0;

        public function ContainerRecentProbe() {
            mouseEnabled = false;
            mouseChildren = false;
            started = getTimer();
            addEventListener(Event.ENTER_FRAME, sample);
            addEventListener(Event.REMOVED_FROM_STAGE, detach);
        }

        public function get attached():Boolean {
            return stage != null && strip != null && host != null && menu != null;
        }

        public function get watchingRecent():Boolean {
            return attached && strip.visible && inventory != null && (inventory.active || requestedAt >= 0);
        }

        // Several changes can arrive during a transfer. Schedule one new request
        // and make the old selection unavailable while the rows are out of date.
        public function invalidateRecent():void {
            if (!watchingRecent) return;
            refreshNeeded = true;
            if (inventory.active) inventory.waitingForRecent = true;
        }

        // A cached menu can still own the same Loader. Reset it on the next
        // open after FallUI is ready, rather than loading another copy.
        public function queueReopen():Boolean {
            if (!attached) return false;
            requestedAt = -1;
            refreshNeeded = false;
            removeEventListener(Event.ENTER_FRAME, maintain);
            strip.visible = false;
            started = getTimer();
            addEventListener(Event.ENTER_FRAME, sample);
            return true;
        }

        private function detach(event:Event):void {
            removeEventListener(Event.ENTER_FRAME, sample);
            removeEventListener(Event.REMOVED_FROM_STAGE, detach);
            removeEventListener(Event.ENTER_FRAME, maintain);
            stopGuards();
            if (inventory) inventory.forget();
            if (host && "NewInventoryContainerRecent" in host && host.NewInventoryContainerRecent === this) {
                delete host.NewInventoryContainerRecent;
            }
            inventory = null;
            host = null;
            menu = null;
            if (strip) {
                strip.removeEventListener(MouseEvent.MOUSE_DOWN, consume);
                strip.removeEventListener(MouseEvent.MOUSE_UP, consume);
                allButton.removeEventListener(MouseEvent.CLICK, choose);
                newButton.removeEventListener(MouseEvent.CLICK, choose);
                mouseChildren = false;
            }
        }

        // Allow FallUI to finish building its panel before measuring it. Stop
        // polling after the readiness timeout so an unsupported layout stays usable.
        private function sample(event:Event):void {
            if (!stage || stage.numChildren == 0) return;
            var elapsed:int = getTimer() - started;
            if (elapsed < 350) return;
            host = stage.getChildAt(0);
            var message:String;
            try {
                var holder:Object = "FilterHolder_mc" in host ? host.FilterHolder_mc : null;
                var currentMenu:Object = holder && "Menu_mc" in holder ? holder.Menu_mc :
                    ("PlayerInventory_mc" in host ? host : ("Menu_mc" in host ? host.Menu_mc : null));
                if (currentMenu && currentMenu.mod && currentMenu.mod.isReady() && currentMenu.visible) {
                    if (strip) {
                        if (currentMenu === menu) showAll();
                        else {
                            stopGuards();
                            if (inventory) inventory.forget();
                            inventory = null;
                        }
                    }
                    menu = currentMenu;
                    message = placeControls(menu);
                } else if (elapsed >= 2000) {
                    message = "layout readiness timed out";
                } else {
                    return;
                }
            } catch (error:Error) {
                message = "controls error " + error.toString().substr(0, 120);
            }
            removeEventListener(Event.ENTER_FRAME, sample);
            report(message);
        }

        // Only mode 0 uses this transfer layout. Measure the active header style
        // before installing controls to avoid covering a category or inventory row.
        private function placeControls(menu:Object):String {
            var mode:int = menu.getUiMode();
            if (mode != 0) return "skipped mode=" + mode;
            var panel:MovieClip = menu.PlayerInventory_mc as MovieClip;
            var header:Object = panel.PlayerListHeader;
            var bracket:DisplayObject = panel.PlayerBracketBackground_mc as DisplayObject;
            var border:DisplayObject = panel.PlayerList_mc.border as DisplayObject;
            var backdrop:Rectangle = bracket.getBounds(panel);
            var listBounds:Rectangle = border.getBounds(panel);
            var rowTop:Number = listBounds.top;
            var position:Point;
            var compact:Boolean = false;
            var layout:String = header.visible ? "title" : "icons";
            if (header.visible) {
                var title:TextField = header.textField as TextField;
                var xMin:Number = header.LeftArrow ? Math.min(0, header.LeftArrow.x) : 0;
                var start:Point = panel.globalToLocal(header.localToGlobal(new Point(xMin, title.y)));
                var end:Point = panel.globalToLocal(header.localToGlobal(new Point(header.headerWidth, title.y + title.height)));
                position = ContainerControlPlacement.place(new Rectangle(start.x, start.y, end.x - start.x, end.y - start.y), backdrop, rowTop);
            } else {
                var tabs:Rectangle = iconHeaderBounds(menu, panel);
                if (!tabs) return "icon header unavailable";
                var bounds:Rectangle = ContainerControlPlacement.besideIcons(tabs, backdrop, rowTop);
                if (!bounds) {
                    bounds = ContainerControlPlacement.footer(backdrop, listBounds.bottom, footerObstacles(panel, bracket));
                    if (!bounds || !onScreen(panel, bounds)) return "no space for transfer controls tabsRight=" + tabs.right.toFixed(1) +
                        " panelRight=" + backdrop.right.toFixed(1) + " listBottom=" + listBounds.bottom.toFixed(1) +
                        " panelBottom=" + backdrop.bottom.toFixed(1);
                    layout = "footer";
                }
                position = bounds.topLeft;
                compact = bounds.width == ContainerControlPlacement.COMPACT_WIDTH;
            }
            if (!position) return "no unobstructed space";
            if (!inventory) {
                var domain:ApplicationDomain = menu.loaderInfo.applicationDomain;
                if (!domain.hasDefinition("M8r.Mod.ContainerListFilterer")) return "FallUI filter unavailable";
                var filterClass:Class = domain.getDefinition("M8r.Mod.ContainerListFilterer") as Class;
                var identity:NativeContainerIdentity = new NativeContainerIdentity(menu, readPlayerRows);
                inventory = new ContainerRecentInventory(menu, function():Object {return new filterClass();}, identity);
            }

            // Map the panel's units into the probe without parenting to FallUI.
            var origin:Point = globalToLocal(panel.localToGlobal(position));
            var xAxis:Point = globalToLocal(panel.localToGlobal(position.add(new Point(1, 0)))).subtract(origin);
            var yAxis:Point = globalToLocal(panel.localToGlobal(position.add(new Point(0, 1)))).subtract(origin);
            if (xAxis.x * yAxis.y - xAxis.y * yAxis.x <= 0) return "unsupported panel transform";
            var matrix:Matrix = new Matrix(xAxis.x, xAxis.y, yAxis.x, yAxis.y, origin.x, origin.y);
            var reused:Boolean = strip != null;
            if (!reused) {
                strip = new Sprite();
                strip.name = "NewInventoryRecentControls";
                strip.mouseEnabled = false;
                strip.tabChildren = false;
                allButton = createButton("ALL");
                newButton = createButton("NEW");
                strip.addEventListener(MouseEvent.MOUSE_DOWN, consume);
                strip.addEventListener(MouseEvent.MOUSE_UP, consume);
                addChild(strip);
                host.NewInventoryContainerRecent = this;
                mouseChildren = true;
            }
            strip.transform.matrix = matrix;
            layoutButtons(compact, layout == "footer" ? 0 : backdrop.right - position.x);
            strip.visible = true;
            return "visible " + (reused ? "reused " : "") + "mode=" + mode + " x=" + position.x.toFixed(1) +
                " y=" + position.y.toFixed(1) + " rowTop=" + rowTop.toFixed(1) + " layout=" + layout +
                (compact ? " compact" : "") + " bridge=1.0.1-fit";
        }

        private function footerObstacles(panel:MovieClip, bracket:DisplayObject):Array {
            var occupied:Array = [];
            for (var i:int = 0; i < panel.numChildren; i++) {
                var child:DisplayObject = panel.getChildAt(i);
                if (!child.visible || child == bracket || child == panel.PlayerList_mc) continue;
                occupied.push(child.getBounds(panel));
            }
            return occupied;
        }

        private function onScreen(panel:MovieClip, bounds:Rectangle):Boolean {
            var first:Point = panel.localToGlobal(bounds.topLeft);
            var last:Point = panel.localToGlobal(bounds.bottomRight);
            return first.x >= 0 && first.y >= 0 && last.x <= stage.stageWidth && last.y <= stage.stageHeight;
        }

        private function iconHeaderBounds(menu:Object, panel:MovieClip):Rectangle {
            var tabber:Object = menu.mod.tabber;
            var active:DisplayObject = tabber ? tabber.curTab as DisplayObject : null;
            while (active && active.parent && active.parent != panel) active = active.parent;
            var holder:DisplayObjectContainer = active as DisplayObjectContainer;
            if (!holder || holder.parent != panel || !holder.visible) return null;

            var bounds:Rectangle;
            for (var i:int = 0; i < holder.numChildren; i++) {
                var tab:DisplayObjectContainer = holder.getChildAt(i) as DisplayObjectContainer;
                if (!tab || !tab.visible || !("isSubTab" in tab) || tab["isSubTab"] || tab.numChildren == 0) continue;
                // FallUI adds the main icon first and draws a three-unit hit margin.
                // Measuring that icon excludes the nested subtabs from the main tab band.
                var icon:DisplayObject = tab.getChildAt(0);
                if (icon.scaleX <= 0 || icon.scaleY <= 0) continue;
                var iconBounds:Rectangle = icon.getBounds(panel);
                var a:Point = panel.globalToLocal(tab.localToGlobal(new Point(-3, -3)));
                var b:Point = panel.globalToLocal(tab.localToGlobal(new Point(icon.width / icon.scaleX + 3, icon.height / icon.scaleY + 3)));
                var tabBounds:Rectangle = iconBounds.union(new Rectangle(a.x, a.y, b.x - a.x, b.y - a.y));
                bounds = bounds ? bounds.union(tabBounds) : tabBounds;
            }
            return bounds;
        }

        private function layoutButtons(compact:Boolean, available:Number):void {
            buttonWidth = compact ? ContainerControlPlacement.COMPACT_BUTTON_WIDTH : 59;
            newButton.x = compact ? buttonWidth + ContainerControlPlacement.COMPACT_BUTTON_GAP : 67;
            for each (var button:Sprite in [allButton, newButton]) {
                var text:TextField = button.getChildAt(0) as TextField;
                var format:TextFormat = text.defaultTextFormat;
                format.size = compact ? 14 : 16;
                text.setTextFormat(format);
                text.y = compact ? 2 : 0;
                text.width = buttonWidth;
                text.height = ContainerControlPlacement.HEIGHT - text.y;
            }
            paint(allButton, true);
            paint(newButton, false);
            // Quantity and age are optional when the category icons leave little space.
            var hintWidth:Number = available - 144;
            if (hintWidth >= 50 && !hint) {
                hint = label("", hintWidth, 14);
                hint.x = 136;
                hint.y = 2;
            }
            if (hint) {
                if (hintWidth >= 50) {
                    hint.width = hintWidth;
                    if (!hint.parent) strip.addChild(hint);
                } else if (hint.parent == strip) strip.removeChild(hint);
            }
        }

        private function createButton(text:String):Sprite {
            var button:Sprite = new Sprite();
            button.name = text;
            button.mouseChildren = false;
            button.tabEnabled = false;
            button.buttonMode = true;
            button.useHandCursor = false;
            button.addChild(label(text, 59, 16));
            button.addEventListener(MouseEvent.CLICK, choose);
            strip.addChild(button);
            return button;
        }

        private function label(text:String, width:Number, size:int):TextField {
            var field:TextField = new TextField();
            field.defaultTextFormat = new TextFormat("$MAIN_Font", size, 0xFFFFFF, false, null, null, null, null, "center");
            field.selectable = false;
            field.mouseEnabled = false;
            field.width = width;
            field.height = ContainerControlPlacement.HEIGHT;
            field.text = text;
            return field;
        }

        private function paint(button:Sprite, selected:Boolean):void {
            button.graphics.clear();
            button.graphics.lineStyle(1, 0xC9D8D0);
            button.graphics.beginFill(selected ? 0x476759 : 0x17241E, 0.95);
            button.graphics.drawRect(0, 0, buttonWidth, ContainerControlPlacement.HEIGHT);
            button.graphics.endFill();
        }

        private function consume(event:MouseEvent):void {
            event.stopPropagation();
        }

        private function choose(event:MouseEvent):void {
            consume(event);
            if (event.currentTarget == allButton) {
                showAll();
                report("selected ALL");
                return;
            }
            if (!inventory || !canActivate()) {
                setHint("NEW unavailable");
                report("NEW refused: input or transfer busy");
                return;
            }
            if (requestedAt >= 0) return;
            busyReplies = 0;
            requestRecent();
        }

        // Papyrus echoes this ID. Only the outstanding request can update NEW,
        // even if an older reply arrives after a switch to ALL and back.
        private function requestRecent():void {
            refreshNeeded = false;
            requestedAt = getTimer();
            requestId++;
            setHint(inventory.active ? "Updating..." : "Loading NEW...");
            addEventListener(Event.ENTER_FRAME, maintain);
            report("request", requestId);
        }

        private function canActivate():Boolean {
            return menu && menu.visible && menu.uiPlatform === 0 && !menu.QuantityMenu_mc.opened &&
                !menu.PlayerInventory_mc.PlayerList_mc.disableInput &&
                menu.mod.modBulkTransferController && !menu.mod.modBulkTransferController.hasActiveTransfer();
        }

        private function readPlayerRows(source:Array):Object {
            var api:Object = "f4se" in host && host.f4se && host.f4se.plugins ?
                host.f4se.plugins.NewInventoryIdentityProbe : null;
            if (!api || !api.ReadPlayerRows) return {ok:false, status:"native helper not loaded"};
            return api.ReadPlayerRows(source);
        }

        // The player's event ledger can be updated before or after FallUI
        // rebuilds the list. A newer event invalidates an in-flight snapshot.
        public function acceptRecent(id:int, packed:String, ages:Boolean):Boolean {
            if (requestedAt < 0 || id != requestId) return false;
            requestedAt = -1;
            if (refreshNeeded) return false;
            if (!canActivate() || packed == "busy") {
                if (inventory.active) {
                    refreshNeeded = ++busyReplies < 4;
                    if (!refreshNeeded) setHint("Click NEW to retry");
                    return false;
                }
                showAll();
                setHint("Try NEW again");
                return false;
            }
            busyReplies = 0;
            var rows:Array = [];
            if (packed.length > 3200) {
                showAll();
                setHint("NEW unavailable");
                return false;
            }
            // Papyrus sends signed FormIDs as decimal text. Convert them back to
            // the unsigned IDs used by the native helper before matching rows.
            if (packed) for each (var record:String in packed.split(";")) {
                var values:Array = record.split(",");
                if (values.length != 3 || !/^-?[0-9]+$/.test(values[0]) ||
                    !/^[0-9]+$/.test(values[1]) || !/^[0-9]+$/.test(values[2])) {
                    showAll();
                    setHint("NEW unavailable");
                    return false;
                }
                var age:int = int(values[2]);
                rows.push({baseID:uint(Number(values[0])),recent:int(values[1]),ageText:age < 60 ? "now" : int(age/60) + "m"});
            }
            if (rows.length > 96) {
                showAll();
                setHint("NEW unavailable");
                return false;
            }
            inventory.setRows(rows, ages);
            if (!inventory.active) startGuards();
            if (!inventory.activate()) {
                var failure:String = inventory.status;
                showAll();
                setHint("NEW unavailable");
                report("filter rejected: " + failure);
                return false;
            }
            paint(allButton, false);
            paint(newButton, true);
            updateHint();
            report("filter active rows=" + inventory.rowCount);
            return true;
        }

        private function startGuards():void {
            menu.addEventListener(MouseEvent.MOUSE_UP, guardBulkMouse, true, 500);
            menu.addEventListener(MouseEvent.MOUSE_DOWN, guardBulkMouse, true, 500);
            menu.addEventListener("SetPlatform", restoreForPlatform, false, 500);
        }

        private function stopGuards():void {
            if (!menu) return;
            menu.removeEventListener(MouseEvent.MOUSE_UP, guardBulkMouse, true);
            menu.removeEventListener(MouseEvent.MOUSE_DOWN, guardBulkMouse, true);
            menu.removeEventListener("SetPlatform", restoreForPlatform);
        }

        private function restoreForPlatform(event:Event):void {
            if (menu.uiPlatform !== 0) showAll();
        }

        private function guardBulkMouse(event:MouseEvent):void {
            if (!inventory.active) return;
            // FallUI's matched bulk buttons are direct BetterButton children of
            // the player panel; the right-side button has a different parent.
            var panel:DisplayObject = menu.PlayerInventory_mc as DisplayObject;
            var node:DisplayObject = event.target as DisplayObject;
            while (node && node.parent !== panel) node = node.parent;
            if (node && getQualifiedClassName(node) == "M8r.Components::BetterButton") {
                event.stopImmediatePropagation();
                event.preventDefault();
                setHint("Bulk: use ALL");
                report("blocked player bulk click");
            }
        }

        private function showAll():void {
            requestedAt = -1;
            refreshNeeded = false;
            busyReplies = 0;
            removeEventListener(Event.ENTER_FRAME, maintain);
            if (inventory && inventory.active) inventory.release();
            stopGuards();
            paint(allButton, true);
            paint(newButton, false);
            setHint("");
        }

        // Keep row visibility in sync every frame, but poll for source changes
        // less often. During a refresh, hide temporary ALL rows without changing
        // the selected button or taking focus away from the other panel.
        private function maintain(event:Event):void {
            if (!stage || !menu || !menu.visible) return;
            if (inventory.active && menu.uiPlatform !== 0) {
                showAll();
                return;
            }
            inventory.maintainRowPresentation();
            var now:int = getTimer();
            if (requestedAt >= 0 && now - requestedAt > 2500) {
                requestedAt = -1;
                setHint("Click NEW to retry");
            }
            if (now - lastUpdate >= 160) {
                lastUpdate = now;
                if (inventory.active && inventory.status != "updating inventory" && inventory.sourceChanged()) {
                    inventory.cancelPlayerQuantity();
                    if (!inventory.waitingForRecent) invalidateRecent();
                }
                if (inventory.active && inventory.waitingForRecent) {
                    inventory.hideUnfilteredRows();
                }
                if (refreshNeeded && requestedAt < 0 && canActivate()) requestRecent();
                if (inventory.active && !inventory.waitingForRecent && !inventory.refresh()) {
                    var status:String = inventory.status;
                    showAll();
                    setHint("NEW unavailable");
                    report("restored ALL: " + status);
                } else if (inventory.active && !inventory.waitingForRecent && requestedAt < 0) updateHint();
            }
            if (requestedAt < 0 && !refreshNeeded && !inventory.active) removeEventListener(Event.ENTER_FRAME, maintain);
        }

        private function updateHint():void {
            if (inventory.status == "updating inventory") setHint("Updating...");
            else if (!inventory.rowCount) setHint("No recent items");
            else setHint(inventory.selectionHelp().split(" | ")[0]);
        }

        private function setHint(value:String):void {
            if (hint) hint.text = value;
        }

        private function report(message:String, request:int = 0):void {
            if (!stage || !host) return;
            var api:Object = "f4se" in host ? host.f4se : null;
            if (api && "SendExternalEvent" in api) {
                api.SendExternalEvent("NewInventoryContainerRecent065", message, request);
            }
        }
    }
}
