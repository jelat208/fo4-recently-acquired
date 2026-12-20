package {
    import flash.display.MovieClip;
    import flash.events.MouseEvent;
    import flash.events.Event;

    // Reuse the installed inventory page. No inventory-changing Papyrus calls,
    // guessed instance IDs, or replacement game/FallUI movies.
    public class NativeRecentInventory {
        public var active:Boolean = false;
        public var status:String = "waiting for inventory";
        public var rowCount:int = 0;
        private var menu:Object;
        private var page:Object;
        private var list:Object;
        private var owned:Array;
        private var specs:Array = [];
        private var stamp:String = "";
        private var revision:int = 0;
        private var showAge:Boolean = true;
        private var changing:Boolean = false;
        private var savedSort:String;
        private var savedSorting:Function;
        private var savedDesc:Boolean;
        private var savedSearch:String;
        private var savedFilter:int;
        private var savedSub:int;
        private var dirty:Boolean = true;
        private var lastSource:Array;
        private var nameOrder:Boolean = false;

        public function get byName():Boolean { return nameOrder; }

        public function NativeRecentInventory(hostMenu:Object) { menu = hostMenu; }

        public function setRows(rows:Array, ages:Boolean):void {
            specs = rows.concat(); showAge = ages; revision++; stamp = ""; dirty = true;
        }

        public function invalidate():void { dirty = true; }

        // FallUI can replace the inventory array while keeping the page alive.
        // Reuse the filtered list only while both the source and our copy are current.
        public function refresh():Boolean {
            if (changing) return active;
            var current:Object = menu.CurrentPage;
            if (!current || !current.List_mc || !current.modSetItemList ||
                !current.onListSelectionChange || !(menu.DataObj.InvItems is Array)) {
                release();
                status = "native inventory unavailable"; return false;
            }
            var candidate:Object = current.List_mc;
            if (!candidate.mod || !candidate.mod.bModUseFakeIndex || !candidate.filterer) {
                release();
                status = "original inventory indices unavailable"; return false;
            }
            if (!dirty && active && page === current && list.entryList === owned &&
                lastSource === menu.DataObj.InvItems) return true;
            dirty = false;
            var hasIdentity:Boolean = false;
            for each (var sourceItem:Object in menu.DataObj.InvItems) {
                if (sourceItem && uint(sourceItem.formID) && sourceItem.nodeID !== undefined) hasIdentity = true;
            }
            if (specs.length && menu.DataObj.InvItems.length && !hasIdentity) {
                release(); status = "native item identities unavailable"; return false;
            }
            changing = true;
            try {
                if (page !== current) {
                    release();
                    page = current; list = candidate;
                    savedSort = list.mod.modSortKey; savedDesc = list.mod.modSortDesc;
                    savedSorting = list.mod.modSortingCallable;
                    savedSearch = list.filterer.mod.searchStr;
                    savedFilter = list.filterer.itemFilter;
                    savedSub = list.filterer.mod.subSubItemFilter;
                    list.filterer.mod.searchStr = "";
                    list.mod.modSortKey = "_niRank"; list.mod.modSortDesc = false;
                    list.mod.modSortingCallable = sortRows;
                    // Catch stale mouse activation before the native ITEM_PRESS callback.
                    list.addEventListener(MouseEvent.MOUSE_DOWN, guardMouse, true, 200, true);
                    list.addEventListener(MouseEvent.CLICK, guardMouse, true, 200, true);
                    list.addEventListener("BSScrollingList::itemPress", guardItemPress, true, 200, true);
                    list.addEventListener("BSScrollingList::itemPress", guardItemPress, false, 200, true);
                }
                var nativeRows:Array = menu.DataObj.InvItems as Array;
                lastSource = nativeRows;
                var signature:String = String(revision);
                for (var i:int=0; i<nativeRows.length; i++) {
                    var item:Object = nativeRows[i];
                    if (item) signature += "|" + i + ":" + item.formID + ":" + item.nodeID + ":" +
                        item.count + ":" + item.equipState + ":" + item.favorite + ":" + item.text;
                }
                active = true;
                if (signature != stamp || list.entryList !== owned) {
                    // Never leave a quantity/favorite dialog attached to a new row/index.
                    if (page.CanLowerPipboy && !page.CanLowerPipboy()) page.onCancelPress();
                    var selected:Object = list.selectedEntry;
                    var selectedNode:* = selected && selected._niOwned ? selected.nodeID : undefined;
                    var selectedCurrency:Boolean = selected && selected._niCurrency;
                    var wanted:Object = {};
                    var caps:Object = null;
                    for each (var spec:Object in specs) {
                        if (uint(spec.baseID) == 15) caps = spec;
                        else if (uint(spec.baseID)) wanted[uint(spec.baseID)] = spec;
                    }
                    // A single pickup total can match several modified weapons or pieces
                    // of armor. Count matches before deciding how to label each one.
                    var variants:Object = {};
                    for each (item in nativeRows) if (eligible(item, wanted)) {
                        var id:uint = uint(item.formID);
                        variants[id] = int(variants[id]) + 1;
                    }
                    var filtered:Array = [];
                    var enrichedByIndex:Object = {};
                    for each (var enriched:Object in list.entryList) {
                        if (enriched && !enriched._niOwned && enriched._indexOrig !== undefined && enriched._extraData)
                            enrichedByIndex[int(enriched._indexOrig)] = enriched;
                    }
                    for (i=0; i<nativeRows.length; i++) {
                        item = nativeRows[i];
                        if (!eligible(item, wanted)) continue;
                        spec = wanted[uint(item.formID)];
                        var copy:Object = {};
                        for (var key:String in item) copy[key] = item[key];
                        // FallUI expects a Dictionary for optional extra data. Preserve the
                        // parser's enrichment only for this exact native node/index.
                        enriched = enrichedByIndex[i];
                        if (enriched && uint(enriched.nodeID) == uint(item.nodeID)) copy._extraData = enriched._extraData;
                        // Keep full carried stack count and native identity. Recent is a label,
                        // never an instruction to drop an entire stack or guess a variant.
                        copy._indexOrig = i; copy._niOwned = true;
                        copy._niName = String(item.text);
                        copy._niRank = specs.indexOf(spec); copy._virtual = false;
                        copy._flagIsGrouped = false;
                        copy.text = String(item.text) + "  [" + spec.recent +
                            (int(variants[uint(item.formID)]) > 1 ? " new across variants" : " new") +
                            (showAge ? "; " + spec.ageText : "") + "]";
                        filtered.push(copy);
                    }
                    // Currency is represented by the player counter, not a normal
                    // native inventory stack. Never invent an actionable engine index.
                    if (caps && int(caps.recent) > 0) {
                        filtered.push({text: caps.itemName + "  [" + caps.recent + " new" +
                            (showAge ? "; " + caps.ageText : "") + "]",
                            count:int(caps.recent), formID:15, _indexOrig:-1, _niName:caps.itemName,
                            _niOwned:true, _niCurrency:true, _niRank:specs.indexOf(caps),
                            _virtual:true, subFilter:1, subSubFilter:0, filterFlag:1,
                            _flagIsGrouped:false, canFavorite:false, equipState:0});
                    }
                    filtered.sortOn("_niRank", Array.NUMERIC);
                    owned = filtered; stamp = signature; rowCount = filtered.length;
                    page.modSetItemList(owned, -1);
                    var next:int = -1;
                    for (i=0; i<owned.length; i++) {
                        copy = owned[i];
                        if ((selectedCurrency && copy._niCurrency) ||
                            (!selectedCurrency && selectedNode !== undefined && !copy._niCurrency && copy.nodeID === selectedNode)) next = i;
                    }
                    if (next < 0 && owned.length) next = 0;
                    // FallUI's physical-row setter can select a read-only virtual row;
                    // its public selectedIndex getter still returns -1 for currency.
                    list.mod.selectedIndexModNoShift = next;
                    if (next >= 0) page.onListSelectionChange();
                }
                page.visible = true; page.mouseEnabled = true; page.mouseChildren = true;
                status = owned.length ? "interactive" : "no recent carried items";
            } catch (error:Error) {
                release(); status = "native list error: " + error.toString();
            }
            changing = false;
            return active;
        }

        private function eligible(item:Object, wanted:Object):Boolean {
            return item && item.formID !== undefined && item.nodeID !== undefined &&
                uint(item.formID) != 0 && int(item.count) > 0 &&
                !item._virtual && !item.subFilter && !item.subSubFilter &&
                wanted[uint(item.formID)] != null;
        }

        // Sort only our display copies. FallUI still maps the selected row to
        // its original engine index for inspect, use, equip and drop.
        public function toggleSort():void {
            if (changing || !active || page !== menu.CurrentPage || !list || !owned ||
                owned.length < 2 || list.entryList !== owned || lastSource !== menu.DataObj.InvItems ||
                (page.CanLowerPipboy && !page.CanLowerPipboy()) || !validSelection()) return;
            var selected:Object = list.selectedEntry;
            changing = true;
            try {
                nameOrder = !nameOrder;
                list.mod.modSortKey = "_niRank";
                list.mod.modSortDesc = false;
                list.InvalidateData();
                if (list.entryList === owned && page === menu.CurrentPage) {
                    list.mod.selectedIndexModNoShift = owned.indexOf(selected);
                    page.onListSelectionChange();
                }
            } finally {
                changing = false;
                dirty = true;
            }
        }

        // Use the original index to break ties between variants. Sorting by
        // the undecorated name keeps the age and quantity out of the comparison.
        private function sortRows(items:Array, key:String, descending:Boolean):void {
            if (key == "_niRank") {
                if (items !== owned) return;
                if (nameOrder)
                    items.sortOn(["_niName","_indexOrig"], [Array.CASEINSENSITIVE,Array.NUMERIC]);
                else
                    items.sortOn(["_niRank","_indexOrig"], [Array.NUMERIC | (descending ? Array.DESCENDING : 0),Array.NUMERIC]);
            }
            else if (savedSorting != null) savedSorting.call(null, items, key, descending);
        }

        // The same index can refer to another stack after an inventory update.
        // Check the node, form and count again before allowing an item action.
        public function validSelection():Boolean {
            if (!active || !list || list.entryList !== owned) return false;
            var selected:Object = list.selectedEntry;
            if (!selected || !selected._niOwned) return false;
            if (selected._niCurrency) return uint(selected.formID) == 15 && selected._indexOrig === -1;
            var index:int = int(list.selectedIndex);
            var nativeRows:Array = menu.DataObj.InvItems as Array;
            if (!nativeRows || index < 0 || index >= nativeRows.length) return false;
            var item:Object = nativeRows[index];
            return item && uint(item.nodeID) == uint(selected.nodeID) &&
                uint(item.formID) == uint(selected.formID) && int(item.count) == int(selected.count);
        }

        public function currencySelected():Boolean {
            return active && list && list.entryList === owned && list.selectedEntry && list.selectedEntry._niCurrency;
        }

        public function editingSearch():Boolean {
            var field:Object = list && list.mod ? list.mod.modSearchInput : null;
            return field && field.stage && field.stage.focus === field;
        }

        public function searchInteraction(target:Object):Boolean {
            if (!list || !list.mod) return false;
            var field:Object = list.mod.modSearchInput;
            var close:Object = list.mod.modSearchClose_mc;
            return (field && target === field) || (close &&
                (target === close || (target is flash.display.DisplayObject && close.contains(target))));
        }

        public function actionHelp():String {
            var selected:Object = list ? list.selectedEntry : null;
            if (!selected) return "Search filters NEW | Select an item for its available actions";
            if (selected._niCurrency) return "Currency: recent caps only | Inventory actions unavailable";
            var flags:uint = uint(selected.filterFlag);
            if ((flags & 8) != 0) return "Click or Enter: use selected item | Actions use the carried stack";
            if ((flags & 6) != 0) return "Click or Enter: equip/unequip | Actions use the carried stack";
            return "Actions use the selected carried stack";
        }

        private function guardItemPress(event:Event):void {
            if (!currencySelected() && validSelection()) return;
            event.stopImmediatePropagation(); event.preventDefault();
        }

        private function guardMouse(event:MouseEvent):void {
            if (searchInteraction(event.target)) return;
            if (validSelection()) return;
            invalidate();
            refresh();
            // A refresh must not turn this click into activation of a different item.
            event.stopImmediatePropagation(); event.preventDefault();
        }

        public function release():void {
            active = false;
            nameOrder = false;
            if (list) {
                list.removeEventListener(MouseEvent.MOUSE_DOWN, guardMouse, true);
                list.removeEventListener(MouseEvent.CLICK, guardMouse, true);
                list.removeEventListener("BSScrollingList::itemPress", guardItemPress, true);
                list.removeEventListener("BSScrollingList::itemPress", guardItemPress, false);
                list.mod.modSortKey = savedSort; list.mod.modSortDesc = savedDesc;
                list.mod.modSortingCallable = savedSorting;
                list.filterer.mod.searchStr = savedSearch;
                // A native tab update may already have replaced our list/filter.
                if (list.entryList === owned) {
                    var full:Array = [];
                    var nativeRows:Array = menu.DataObj.InvItems as Array;
                    if (nativeRows) for (var i:int=0; i<nativeRows.length; i++) {
                        var item:Object = nativeRows[i];
                        var copy:Object = {};
                        for (var key:String in item) copy[key] = item[key];
                        copy._indexOrig = i; full.push(copy);
                    }
                    list.entryList = full;
                    // Restore the new category's filter when leaving NEW, not NEW's old filter.
                    var filter:int = menu.DataObj.CurrentPage == 1 ? int(menu.DataObj.InvFilter) : savedFilter;
                    list.filterer.mod.setItemFilters(filter, menu.DataObj.CurrentPage == 1 ? 0 : savedSub);
                    list.InvalidateData();
                    list.selectedIndex = -1;
                }
            }
            page = null; list = null; owned = null; stamp = ""; rowCount = 0; lastSource = null; dirty = true;
        }
    }
}
