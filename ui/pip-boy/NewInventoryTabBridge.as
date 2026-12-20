package {
    import flash.display.MovieClip;
    import flash.display.DisplayObject;
    import flash.events.Event;
    import flash.events.MouseEvent;
    import flash.events.KeyboardEvent;
    import flash.system.ApplicationDomain;
    import flash.utils.getTimer;
    import flash.text.TextField;
    import flash.text.TextFormat;

    // Loaded into the existing Pip-Boy; no replacement movie or copied PBT code.
    public dynamic class NewInventoryTabBridge extends MovieClip {
        public var ready:Boolean = false;
        public const supportsRowBatches:Boolean = true;
        public var phase:String = "waiting";
        public var lastError:String = "";
        public var rowCount:int = 0;
        public var headerRefreshes:int = 0;
        public var positionStatus:String = "waiting";
        public var actionStatus:String = "waiting";
        public var nativeRowCount:int = 0;
        private static const ID:String = "NewInventory_Recent_v03";
        private static const OWNER:String = "NewInventoryTab03";
        private var host:Object;
        private var menu:Object;
        private var pbt:Object;
        private var core:Object;
        private var tab:Object;
        private var rows:Array = [];
        private var priorPage:MovieClip;
        private var priorVisible:Boolean;
        private var priorMouse:Boolean;
        private var priorChildren:Boolean;
        private var previousHints:Boolean;
        private var hintsHidden:Boolean = false;
        private var takingPage:Boolean = false;
        private var started:int;
        private var footer:TextField;
        private var headerPage:Object;
        private var headerNameCount:int = -1;
        private var headerTabIndex:uint = uint.MAX_VALUE;
        private var headerPending:Boolean = false;
        private var firstPosition:Boolean = true;
        private var orderedStrip:MovieClip;
        private var inventory:NativeRecentInventory;
        private var maintaining:Boolean = false;
        private var showAges:Boolean = true;
        private var openPending:Boolean = false;
        private var minutesShown:int = 60;
        private var loadingHistory:Boolean = false;
        private var sortHint:Object;
        private var sortClick:Function;
        private var sortPage:Object;
        private static const SORT_NAME:String = "SORT A-Z";
        private static const SORT_RECENT:String = "SORT RECENT";

        public function NewInventoryTabBridge() {
            mouseEnabled = false;
            mouseChildren = false;
            started = getTimer();
            addEventListener(Event.ENTER_FRAME, connect);
            addEventListener(Event.REMOVED_FROM_STAGE, removed);
        }

        private function connect(event:Event):void {
            if (!stage || ready) return;
            try {
                host = stage.getChildAt(0);
                menu = host["Menu_mc"];
                if (!menu || !host["PipboyTabs_loader"] || !host["PipboyTabs_loader"].content) return;
                pbt = host["PipboyTabs_loader"].content;
                var domain:ApplicationDomain = host.loaderInfo.applicationDomain;
                if (!domain.hasDefinition("M8r.Framework.Pipboy.PipboyFwCore")) {
                    phase = "FallUI framework unavailable";
                    return;
                }
                var definition:Object = domain.getDefinition("M8r.Framework.Pipboy.PipboyFwCore");
                core = definition.instance;
                if (!core || !core.isInstalled || !core.pipboyApi || !menu.DataObj) return;
                core.registerHook("ProcessUserEvent:P1T-1", inputGuard, OWNER);
                core.registerHook("BUTUPD_INV", nativeButtonsUpdated, OWNER);
                inventory = new NativeRecentInventory(menu);
                footer = new TextField();
                footer.defaultTextFormat = new TextFormat("$MAIN_Font", 14, 0xFFFFFF);
                footer.x = 40; footer.y = 555; footer.width = 790; footer.height = 25;
                footer.mouseEnabled = false; footer.selectable = false; footer.visible = false;
                // Do not add children to Menu_mc: PBT addresses its active page
                // by child index 4. Own the footer inside our custom tab instead.
                host["NewInventoryTabBridge"] = this;
                stage.addEventListener("PipboyChangeEvent", changed, false, -100, true);
                stage.addEventListener(Event.ENTER_FRAME, maintain, false, -100, true);
                stage.addEventListener(Event.RENDER, rendered, false, -200, true);
                stage.addEventListener(MouseEvent.MOUSE_UP, guardNativeInput, true, 200, true);
                stage.addEventListener(MouseEvent.CLICK, guardNativeInput, true, 200, true);
                stage.addEventListener(KeyboardEvent.KEY_UP, guardNativeInput, true, 200, true);
                ready = true;
                phase = "ready";
                removeEventListener(Event.ENTER_FRAME, connect);
                // Papyrus can take several seconds to reconcile a large saved
                // history. Register the tab now so it remains discoverable.
                loadingHistory = true;
                publishRows([messageRow("Loading recent items...")]);
                phase = "loading history";
            } catch (error:Error) {
                lastError = error.toString();
                phase = "connection error";
            }
            if (getTimer() - started > 10000) removeEventListener(Event.ENTER_FRAME, connect);
        }

        // Papyrus can send one list across several calls. Stage it here until
        // finishRows publishes it, so a partial batch never becomes actionable.
        public function beginRows(minutes:int, diagnostic:String, first:Boolean = true,
                                  ages:Boolean = true, openNew:Boolean = false):Boolean {
            if (!ready) return false;
            firstPosition = first;
            showAges = ages; minutesShown = minutes;
            if (openNew) openPending = true;
            rows = [];
            footer.text = "READ ONLY  |  Last " + minutes + " active play minutes  |  Variants grouped";
            phase = "receiving";
            return true;
        }

        public function appendRow(name:String, recent:int, carried:int, age:Number, baseID:uint = 0):Boolean {
            if (!ready || recent <= 0) return false;
            var ageText:String = age < 60 ? "just now" : Math.floor(age / 60) + "m";
            // PBT renders list labels through htmlText; names must be escaped.
            rows.push({text: escapeHtml(name) + "  [" + recent + " new" + (showAges ? "; " + ageText : "") + "]",
                       baseID:baseID, recent:recent, ageText:ageText, itemName:name,
                       value: recent, basevalue: recent, buffedvalue: recent,
                       maxVal: 0, modifier: 0, filterFlag: 1, formid: 0,
                       qname: "", description: "Read-only recent quantity. Variants sharing a base item are grouped.",
                       stringValue: "", readed: false});
            return true;
        }

        // Each group carries the name, recent count, active seconds since pickup
        // and base FormID. Native inventory rows supply the carried stack count.
        public function appendRows(...values):Boolean {
            if (!ready || values.length == 0 || values.length > 16 || values.length % 4 != 0)
                return false;
            for (var i:int = 0; i < values.length; i += 4)
                appendRow(String(values[i]), int(values[i + 1]), 0, Number(values[i + 2]), uint(values[i + 3]));
            return true;
        }

        private function escapeHtml(value:String):String {
            return value.split("&").join("&amp;").split("<").join("&lt;")
                .split(">").join("&gt;").split('"').join("&quot;");
        }

        private static function messageRow(text:String):Object {
            return {text: text, value: 0, basevalue: 0, buffedvalue: 0, maxVal: 0,
                    modifier: 0, filterFlag: 1, formid: 0, qname: "", description: "",
                    stringValue: "", readed: false};
        }

        private function publishRows(display:Array):void {
            // PBT updates an existing tab with the same ID rather than duplicating it.
            pbt.registerTab(ID, "NEW", 1, 1, {skillsList: display}, 1, 0);
            for each (var candidate:Object in pbt.tabs) {
                if (candidate.aID == ID) { tab = candidate; break; }
            }
            if (!tab) throw new Error("PBT did not expose registered tab");
            if (footer.parent != tab) tab.addChild(footer);
            // PBT appends NEW to the inventory on the normal data update.
            menu.InvalidateData();
            maintain(null);
        }

        public function finishRows():Boolean {
            if (!ready) return false;
            try {
                rowCount = rows.length;
                inventory.setRows(rows, showAges);
                loadingHistory = false;
                publishRows(rows.length ? rows : [messageRow("No recent items")]);
                phase = "registered";
                lastError = "";
                return true;
            } catch (error:Error) {
                lastError = error.toString();
                phase = "registration error";
                return false;
            }
            return false;
        }

        private function isActive():Boolean {
            return ready && tab != null && menu.DataObj != null &&
                int(menu.DataObj.CurrentPage) == 1 && uint(menu.DataObj.CurrentTab) == uint(tab.TabIndex);
        }

        private function changed(event:Event):void {
            if (inventory) inventory.invalidate();
            // PBT appends its name during this event, after the header's normal
            // listener. FallUI only dirties the header when page/selection
            // changes, not when that same names array gains an entry.
            if (ready && tab && menu && menu.DataObj && int(menu.DataObj.CurrentPage) == 1) {
                var page:Object = menu.CurrentPage;
                var names:Array = page ? page.TabNames as Array : null;
                var index:uint = uint(tab.TabIndex);
                if (names && index < names.length && names[index] == "NEW" &&
                    (page !== headerPage || names.length != headerNameCount || index != headerTabIndex)) {
                    headerPage = page;
                    headerNameCount = names.length;
                    headerTabIndex = index;
                    headerPending = true;
                }
            } else {
                headerPage = null;
                headerNameCount = -1;
                headerTabIndex = uint.MAX_VALUE;
                headerPending = false;
            }
            maintain(null);
        }

        // Only the native FallUI list can dispatch item actions. While history is
        // loading or row identities are unavailable, show the read-only PipboyTabs
        // list and keep the underlying page from receiving clicks.
        private function maintain(event:Event):void {
            if (!ready || !menu || maintaining) return;
            maintaining = true;
            try {
                if (event != null && headerPending) {
                    headerPending = false;
                    if (menu.DataObj && int(menu.DataObj.CurrentPage) == 1 && menu.Header_mc) {
                        // Repaint only, on the next frame. Never change native
                        // selection or redispatch PipboyChangeEvent recursively.
                        menu.Header_mc.redrawTabs();
                        headerRefreshes++;
                    }
                }
                layoutFixedTabs();
                if (openPending && menu.DataObj && int(menu.DataObj.CurrentPage) == 1 &&
                    menu.CurrentPage && tab && uint(tab.TabIndex) < menu.CurrentPage.TabNames.length) {
                    openPending = false;
                    menu.TryToSetTab(uint(tab.TabIndex));
                }
                if (isActive()) {
                    bindSortHint();
                    if (!loadingHistory && inventory.refresh()) {
                        updateSortLabel();
                        restorePage();
                        tab.visible = true;
                        tab.mouseEnabled = false; tab.mouseChildren = false;
                        // PBT supplies the header entry; native FallUI owns the visible inventory.
                        if (tab.List_mc) tab.List_mc.visible = false;
                        footer.visible = true;
                        footer.text = inventory.rowCount ? inventory.actionHelp() : "No recent carried items";
                        actionStatus = inventory.status;
                        nativeRowCount = inventory.rowCount;
                        if (!menu.CurrentPage.CanLowerPipboy || menu.CurrentPage.CanLowerPipboy()) {
                            if (stage && (!stage.focus || stage.focus === tab.List_mc)) stage.focus = menu.CurrentPage.List_mc;
                        }
                        maintaining = false;
                        return;
                    }
                    actionStatus = loadingHistory ? "loading history" : "read only: " + inventory.status;
                    nativeRowCount = 0;
                    footer.text = loadingHistory ? "" :
                        "READ ONLY | Last " + minutesShown + " active minutes | Variants grouped";
                    tab.mouseEnabled = true; tab.mouseChildren = true;
                    if (tab.List_mc) tab.List_mc.visible = true;
                    footer.visible = true;
                    var page:MovieClip = menu.CurrentPage as MovieClip;
                    if (!takingPage && page) {
                        priorPage = page;
                        priorVisible = page.visible;
                        priorMouse = page.mouseEnabled;
                        priorChildren = Object(page).mouseChildren;
                        takingPage = true;
                    }
                    if (page) {
                        page.visible = false;
                        page.mouseEnabled = false;
                        Object(page).mouseChildren = false;
                    }
                    if (menu.ButtonHintBar_mc) {
                        if (!hintsHidden) previousHints = menu.ButtonHintBar_mc.visible;
                        hintsHidden = true;
                        menu.ButtonHintBar_mc.visible = false;
                    }
                    tab.visible = true;
                    if (stage && tab.List_mc) stage.focus = tab.List_mc;
                } else {
                    releaseSortHint();
                    inventory.release();
                    restorePage();
                }
            } catch (error:Error) { lastError = error.toString(); phase = "visibility error"; }
            maintaining = false;
        }

        private function nativeButtonsUpdated():void {
            // SetButtons also runs inside modSetItemList while maintain is busy.
            if (isActive()) updateSortLabel();
            if (inventory) inventory.invalidate();
            maintain(null);
        }

        // FallUI's mixed inventory does not have a native category sort mode.
        // Identify Sort by the controller binding even when the PC key is remapped.
        private function bindSortHint():void {
            var page:Object = menu.CurrentPage;
            if (sortPage === page && sortHint) return;
            releaseSortHint();
            if (!page || !("buttonHintDataV" in page)) return;
            for each (var hint:Object in page.buttonHintDataV) {
                if (!hint || (hint.XenonButton != "Xenon_L3" && hint.PSNButton != "PSN_L3")) continue;
                sortPage = page;
                sortHint = hint;
                sortClick = hint.onTextClick;
                hint.onTextClick = sortRecent;
                // Correct a null or invalid mode label before the redirected bar reads it.
                if (hint is flash.events.IEventDispatcher)
                    hint.addEventListener("ButtonHintDataChange", updateSortLabel, false, 200, true);
                updateSortLabel();
                return;
            }
        }

        // The button names the next sort action. FallUI can rewrite the hint
        // during a list refresh, so update it only while NEW owns this page.
        private function updateSortLabel(event:Event = null):void {
            if (!sortHint || !isActive() || menu.CurrentPage !== sortPage) return;
            var label:String = inventory && inventory.byName ? SORT_RECENT : SORT_NAME;
            if (sortHint.ButtonText !== label) sortHint.ButtonText = label;
        }

        private function releaseSortHint():void {
            if (!sortHint) return;
            var hint:Object = sortHint;
            sortHint = null; sortPage = null;
            if (hint is flash.events.IEventDispatcher)
                hint.removeEventListener("ButtonHintDataChange", updateSortLabel);
            if (hint.onTextClick === sortRecent) hint.onTextClick = sortClick;
            sortClick = null;
            // Never restore a corrupt label or overwrite the next tab's own mode.
            if (hint.ButtonText === SORT_NAME || hint.ButtonText === SORT_RECENT)
                hint.ButtonText = "$SORT";
        }

        // Route both the clickable hint and the keyboard shortcut through the
        // same checks. The native category sorter can freeze on a mixed list.
        private function sortRecent():void {
            try {
                if (!isActive() || loadingHistory || !inventory || !inventory.active ||
                    !sortHint || !sortHint.ButtonVisible || !sortHint.ButtonEnabled ||
                    menu.CurrentPage !== sortPage || inventory.editingSearch()) return;
                inventory.toggleSort();
                updateSortLabel();
            } catch (error:Error) {
                // Never fall through to SortItemList if a refresh fails.
                lastError = "NEW sort: " + error.toString();
            }
        }

        private function guardNativeInput(event:Event):void {
            // FallUI intentionally clears selection when opening Search. Its text
            // field and close button must receive events even with zero matches.
            if (inventory && inventory.searchInteraction(event.target)) return;
            if (!isActive() || !inventory || !inventory.active || inventory.validSelection()) return;
            var target:DisplayObject = event.target as DisplayObject;
            if (!target || (!menu.CurrentPage.contains(target) &&
                (!menu.ButtonHintBar_mc || !menu.ButtonHintBar_mc.contains(target)))) return;
            inventory.invalidate(); inventory.refresh();
            event.stopImmediatePropagation(); event.preventDefault();
        }

        private function fixedStrip():MovieClip {
            if (!ready || !tab || !menu || !menu.DataObj || int(menu.DataObj.CurrentPage) != 1 ||
                !menu.Header_mc || !menu.CurrentPage) return null;
            var names:Array = menu.CurrentPage.TabNames as Array;
            if (!names || uint(tab.TabIndex) >= names.length || names[uint(tab.TabIndex)] != "NEW") return null;
            var strip:MovieClip = menu.Header_mc.getChildByName("FallUI_tabsFixed") as MovieClip;
            return strip && strip.visible ? strip : null;
        }

        private function rendered(event:Event):void {
            if (!ready) return;
            try { layoutFixedTabs(); }
            catch (error:Error) { lastError=error.toString(); positionStatus="layout error"; }
        }

        // Map display positions back to PipboyTabs indices. Moving NEW to the
        // left changes navigation order without changing the IDs of other tabs.
        private function visualOrder(count:int):Array {
            var order:Array = [];
            var recent:int = int(tab.TabIndex);
            if (firstPosition) order.push(recent);
            for (var index:int=0; index<count; index++) {
                if (!firstPosition || index != recent) order.push(index);
            }
            return order;
        }

        private function layoutFixedTabs():void {
            var strip:MovieClip = fixedStrip();
            if (!strip) {
                detachStrip();
                positionStatus = firstPosition ? "waiting for fixed header" : "last";
                return;
            }
            if (!firstPosition && !orderedStrip) { positionStatus = "last"; return; }
            var names:Array = menu.CurrentPage.TabNames as Array;
            var order:Array = visualOrder(names.length);
            // Validate all native chips before moving any. Leave native tabIndex
            // and names array unchanged so clicks still select the right category.
            for each (var nativeIndex:int in order) {
                if (!strip.getChildByName("tfmc_" + nativeIndex)) return;
            }
            var nextX:Number = 10;
            for each (nativeIndex in order) {
                var chip:MovieClip = strip.getChildByName("tfmc_" + nativeIndex) as MovieClip;
                if (chip.x != nextX) chip.x = nextX;
                nextX += chip.width + 16;
            }
            if (firstPosition) {
                if (orderedStrip != strip) {
                    detachStrip();
                    orderedStrip = strip;
                    orderedStrip.addEventListener(MouseEvent.MOUSE_WHEEL, headerWheel, true, 100, true);
                    orderedStrip.addEventListener(MouseEvent.MOUSE_WHEEL, headerWheel, false, 100, true);
                }
                positionStatus = "first";
            } else {
                detachStrip();
                positionStatus = "last";
            }
        }

        private function detachStrip():void {
            if (orderedStrip) orderedStrip.removeEventListener(MouseEvent.MOUSE_WHEEL, headerWheel, true);
            if (orderedStrip) orderedStrip.removeEventListener(MouseEvent.MOUSE_WHEEL, headerWheel, false);
            orderedStrip = null;
        }

        private function navigateVisual(direction:int):void {
            var names:Array = menu.CurrentPage.TabNames as Array;
            var order:Array = visualOrder(names.length);
            var current:int = order.indexOf(int(menu.DataObj.CurrentTab));
            var next:int = current + direction;
            if (current >= 0 && next >= 0 && next < order.length) menu.TryToSetTab(order[next]);
        }

        private function headerWheel(event:MouseEvent):void {
            if (!firstPosition || !fixedStrip()) return;
            if (event.delta != 0) navigateVisual(event.delta > 0 ? -1 : 1);
            event.stopImmediatePropagation();
            event.preventDefault();
        }

        private function restorePage():void {
            if (footer) footer.visible = false;
            if (takingPage && priorPage) {
                priorPage.visible = priorVisible;
                priorPage.mouseEnabled = priorMouse;
                Object(priorPage).mouseChildren = priorChildren;
            }
            if (hintsHidden && menu && menu.ButtonHintBar_mc) menu.ButtonHintBar_mc.visible = previousHints;
            hintsHidden = false;
            takingPage = false;
            priorPage = null;
        }

        // Consume item actions before the hidden ordinary inventory can act on
        // its previous selection. Keep normal page/tab navigation and closing.
        public function inputGuard(control:String, down:Boolean):Boolean {
            // Z maps to L3. FallUI routes releases to SortItemList even without
            // a selection. Always consume both edges on NEW, including in Search.
            if (control == "L3" && isActive()) {
                if (!down) sortRecent();
                return true;
            }
            if (isActive() && inventory && inventory.active && inventory.editingSearch()) return false;
            if (firstPosition && fixedStrip()) {
                if (control == "StrafeLeft" || control == "Left") {
                    if (!down) navigateVisual(-1); return true;
                }
                if (control == "StrafeRight" || control == "Right") {
                    if (!down) navigateVisual(1); return true;
                }
            }
            if (!isActive()) return false;
            if (inventory && inventory.active) {
                // Modal Cancel/Accept and normal native item handling stay with FallUI.
                if (control == "Cancel" || control == "Pipboy") return false;
                if (inventory.currencySelected() && (control == "XButton" || control == "Activate" ||
                    control == "Accept" || control == "R3" || control == "RShoulder")) return true;
                if (!inventory.validSelection()) {
                    inventory.invalidate(); inventory.refresh();
                    if (control == "XButton" || control == "Activate" || control == "Accept" ||
                        control == "R3" || control == "RShoulder") return true;
                }
                return false;
            }
            if (control == "Cancel" || control == "Pipboy") return false;
            if (control == "StrafeLeft" || control == "Left") {
                if (!down) menu.gotoPrevTab(); return true;
            }
            if (control == "StrafeRight" || control == "Right") {
                if (!down) menu.gotoNextTab(); return true;
            }
            if (control == "Forward" || control == "LTrigger") {
                if (!down) menu.gotoPrevPage(); return true;
            }
            if (control == "Back" || control == "RTrigger") {
                if (!down) menu.gotoNextPage(); return true;
            }
            // List scrolling is handled by its focused Scaleform list. No item
            // action is dispatched to inventory or an external-event callback.
            return true;
        }

        public function dispose():void {
            releaseSortHint();
            // Restore native chip positions only while still on INV. The game
            // owns the header layout after a main-page change.
            firstPosition = false;
            layoutFixedTabs();
            detachStrip();
            headerPending = false;
            headerPage = null;
            restorePage();
            if (inventory) inventory.release();
            if (core) core.unregisterHook("ProcessUserEvent:P1T-1", inputGuard, OWNER);
            if (core) core.unregisterHook("BUTUPD_INV", nativeButtonsUpdated, OWNER);
            if (stage) {
                stage.removeEventListener("PipboyChangeEvent", changed);
                stage.removeEventListener(Event.ENTER_FRAME, maintain);
                stage.removeEventListener(Event.RENDER, rendered);
                stage.removeEventListener(MouseEvent.MOUSE_UP, guardNativeInput, true);
                stage.removeEventListener(MouseEvent.CLICK, guardNativeInput, true);
                stage.removeEventListener(KeyboardEvent.KEY_UP, guardNativeInput, true);
            }
            removeEventListener(Event.ENTER_FRAME, connect);
            if (footer && footer.parent) footer.parent.removeChild(footer);
            ready = false;
        }

        private function removed(event:Event):void { dispose(); }
    }
}
