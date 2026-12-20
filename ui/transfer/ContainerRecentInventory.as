package {
    import flash.events.Event;
    import flash.events.MouseEvent;
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.utils.getTimer;

    // Session-only copies of FallUI's actual player rows. Never resolve by name,
    // change carried counts, or apply the recent filter to the other inventory.
    public class ContainerRecentInventory {
        public var active:Boolean = false;
        public var status:String = "ALL";
        public var rowCount:int = 0;
        public var waitingForRecent:Boolean = false;
        private var menu:Object;
        private var identity:NativeContainerIdentity;
        private var snapshot:Object;
        private var retrySince:int=-1;
        private var list:Object;
        private var filterFactory:Function;
        private var savedFilter:Object;
        private var savedSort:String;
        private var savedDesc:Boolean;
        private var savedSorting:Function;
        private var owned:Array;
        private var filter:Object;
        private var specs:Array = [];
        private var ages:Boolean = true;
        private var revision:int = 0;
        private var stamp:String = "";
        private var changing:Boolean = false;
        private var rawSource:Array;
        private var rawRows:Array;
        private var rawCounts:Array;
        private var rowHolder:DisplayObject;
        private var rowsConcealedAt:int = -1;

        public function ContainerRecentInventory(host:Object, factory:Function, nativeIdentity:NativeContainerIdentity=null) {
            menu = host; filterFactory = factory; identity=nativeIdentity;
        }

        public function setRows(rows:Array, showAge:Boolean):void {
            specs = rows.concat(); ages = showAge; revision++;
            waitingForRecent = false;
        }

        public function hideUnfilteredRows():void {
            // FallUI may rebuild its normal list while the refreshed history is pending.
            if (list.entryList !== owned && list.entryList.length > 0) {
                list.entryList = [];
                list.mod.selectedIndexModNoShift = -1;
                list.InvalidateData();
            }
        }

        public function activate():Boolean {
            if (active) return refresh();
            list = menu.PlayerInventory_mc.PlayerList_mc;
            if (!list || !list.mod || !list.mod.bModUseFakeIndex || !list.filterer ||
                !(menu.playerListArray is Array)) { status = "native list unavailable"; return false; }
            savedFilter = list.filterer;
            savedSort = list.mod.modSortKey; savedDesc = list.mod.modSortDesc;
            savedSorting = list.mod.modSortingCallable;
            rowHolder = (list as DisplayObjectContainer).getChildByName("entryHolder_mc");
            list.addEventListener("BSScrollingList::itemPress", guardPress, true, 300, true);
            list.addEventListener("BSScrollingList::itemPress", guardPress, false, 300, true);
            menu.addEventListener("BSScrollingList::itemPress", afterItemPress, false, -300, true);
            menu.addEventListener("QuantityMenu::quantityConfirmed", guardQuantity, true, 400, true);
            menu.addEventListener("QuantityMenu::quantityConfirmed", guardQuantity, false, 400, true);
            active = true; stamp = "";
            return refresh();
        }

        public function refresh():Boolean {
            if (!active || changing) return active;
            changing = true;
            try {
                var source:Array = menu.playerListArray;
                var signature:String = String(revision);
                for (var i:int = 0; i < source.length; i++) {
                    var row:Object = source[i];
                    if (row) signature += "|" + i + ":" + row.formID + ":" + row.count +
                        ":" + row.text + ":" + row.equipState + ":" + row.favorite;
                }
                var sameObjects:Boolean = true;
                if (owned) for each (var old:Object in owned) {
                    if (source[int(old._indexOrig)] !== old._niSource) sameObjects = false;
                }
                // Check category selection separately from search. A query can exclude
                // rows even when every category is enabled.
                var nativeCategoryApplied:Boolean = filter && list.filterer === filter && int(filter.itemFilter) != -1;
                if (filter && list.filterer === filter && filter.isAllIncluded != null) {
                    var query:String = filter.mod.searchStr;
                    filter.mod.searchStr = "";
                    nativeCategoryApplied = !filter.isAllIncluded();
                    filter.mod.searchStr = query;
                }
                if (signature == stamp && sameObjects && list.entryList === owned && list.filterer === filter && !nativeCategoryApplied) {
                    changing = false; return true;
                }
                // Native quantities are attached to their previous row and count.
                // Cancel before a refresh can remap either of those values.
                var wanted:Object = {};
                var needsIdentity:Boolean=false;
                for each (var spec:Object in specs) if(uint(spec.baseID) && uint(spec.baseID)!=15 && int(spec.recent)>0) {
                    wanted[uint(spec.baseID)] = spec; needsIdentity=true;
                }
                snapshot=null;
                if(needsIdentity && source.length) {
                    snapshot=identity ? identity.capture() : null;
                    if(!snapshot) {
                        // The native and UI arrays can update on different frames. Keep NEW
                        // empty during a short retry window instead of guessing row identities.
                        if(identity && identity.retryable) {
                            if(retrySince<0) retrySince=getTimer();
                            if(getTimer()-retrySince<3000) {
                                cancelPlayerQuantity();
                                list.entryList=[];list.mod.selectedIndexModNoShift=-1;list.InvalidateData();
                                rowCount=0;stamp="";status="updating inventory";changing=false;return true;
                            }
                        }
                        release(); status=identity ? identity.status : "native helper unavailable";
                        changing=false; return false;
                    }
                }
                retrySince=-1;
                cancelPlayerQuantity();
                var selected:Object = list.selectedEntry;
                var selectedSource:Object = selected ? selected._niSource : null;
                var search:String = list.filterer.mod.searchStr;
                filter = filterFactory();
                filter.mod.searchStr = search;
                var variants:Object = {};
                if(snapshot) for each(var nativeRow:Object in snapshot.rows) if(eligible(nativeRow,wanted)) {
                    variants[nativeRow.baseID]=int(variants[nativeRow.baseID])+1;
                }
                owned = [];
                var selectedPhysical:int = -1;
                for (i = 0; i < source.length; i++) {
                    row = source[i];
                    nativeRow=snapshot ? snapshot.rows[i] : null;
                    if (!eligible(nativeRow, wanted)) continue;
                    spec = wanted[nativeRow.baseID];
                    var copy:Object = {};
                    for (var key:String in row) copy[key] = row[key];
                    copy.formID=nativeRow.baseID; copy._niNative=nativeRow;
                    copy._indexOrig = i; copy._niSource = row; copy._niOwned = true;
                    copy._niSourceText = String(row.text);
                    copy._niRank = specs.indexOf(spec);
                    // FallUI bulk transfer validates the original text against
                    // its native source. Keep it byte-for-byte and show recent
                    // quantity/age for the selected item in our filter strip.
                    copy._niRecent = int(spec.recent); copy._niAge = spec.ageText;
                    copy._niVariants = int(variants[nativeRow.baseID]);
                    owned.push(copy);
                }
                // Preserve selection by source object across reordering. The physical
                // position selects a visible row, while _indexOrig identifies the item.
                owned.sortOn("_niRank", Array.NUMERIC);
                for (i = 0; i < owned.length; i++) if (owned[i]._niSource === selectedSource) selectedPhysical = i;
                list.mod.modSortKey = "_niRank"; list.mod.modSortDesc = false;
                list.mod.modSortingCallable = sortRows;
                list.filterer = filter;
                list.entryList = owned;
                list.InvalidateData();
                if(selectedPhysical>=0 && !filter.EntryMatchesFilter(owned[selectedPhysical])) selectedPhysical=-1;
                if(selectedPhysical<0) for(i=0;i<owned.length;i++) if(filter.EntryMatchesFilter(owned[i])) {
                    selectedPhysical=i; break;
                }
                list.mod.selectedIndexModNoShift = selectedPhysical;
                rawSource = source;
                rawRows = source.concat();
                rawCounts = source.map(function(raw:Object, index:int, rows:Array):* { return raw ? raw.count : null; });
                rowCount = owned.length; stamp = signature;
                status = rowCount ? "interactive" : "no recent carried items";
                revealRows();
            } catch (error:Error) {
                release(); status = "container list unavailable: " + error.toString();
            }
            changing = false; return active;
        }

        private function eligible(row:Object, wanted:Object):Boolean {
            return row && row.baseID && row.baseID!=15 && row.count>0 && wanted[row.baseID]!=null;
        }

        private function sortRows(items:Array, key:String, descending:Boolean):void {
            if (key == "_niRank") items.sortOn(key, Array.NUMERIC | (descending ? Array.DESCENDING : 0));
            else if (savedSorting != null) savedSorting(items, key, descending);
        }

        // Recheck both the displayed row and its native stack group before a
        // transfer. A matching label alone cannot distinguish item variants.
        public function validSelection():Boolean {
            if (!active || changing || waitingForRecent || !list || sourceChanged()) return false;
            var selected:Object = list.selectedEntry;
            if (!selected || !selected._niOwned || !filter.EntryMatchesFilter(selected)) return false;
            var index:int = int(list.selectedIndex);
            var source:Array = menu.playerListArray;
            if (index < 0 || index >= source.length) return false;
            var row:Object = source[index];
            return row && row === selected._niSource && Number(row.count) == Number(selected.count) &&
                String(row.text) == selected._niSourceText && identity && identity.matches(selected._niNative);
        }

        public function playerQuantity():Boolean {
            return active && menu.QuantityMenu_mc.opened && menu.QuantityMenu_mc.prevFocus === list;
        }

        // The recent count describes pickup history. The quantity dialog can
        // move up to the full carried count of the verified stack.
        public function acceptsTransfer(index:*, quantity:*):Boolean {
            if(typeof index!="number" || typeof quantity!="number" || !isFinite(Number(index)) ||
                !isFinite(Number(quantity)) || Math.floor(Number(index))!=Number(index) ||
                Math.floor(Number(quantity))!=Number(quantity) || Number(quantity)<1 || !validSelection()) return false;
            var row:Object=list.selectedEntry;
            return Number(index)==Number(row._indexOrig) && Number(quantity)<=Number(row.count);
        }

        public function selectionHelp():String {
            var row:Object = list ? list.selectedEntry : null;
            if (!row || !row._niOwned) return "Select a recent item";
            return row._niRecent + (int(row._niVariants) > 1 ? " new across variants" : " new") +
                (ages ? "; " + row._niAge : "") + " | Transfer uses carried stack";
        }

        public function cancelPlayerQuantity():void {
            if (playerQuantity()) menu.onQuantityCanceled();
        }

        public function searchInteraction(target:Object):Boolean {
            if (!list || !list.mod) return false;
            var field:Object = list.mod.modSearchInput;
            var close:Object = list.mod.modSearchClose_mc;
            return (field && target === field) || (close && (target === close ||
                (target is DisplayObject && close.contains(target))));
        }

        private function guardPress(event:Event):void {
            if (validSelection()) return;
            event.stopImmediatePropagation(); event.preventDefault();
        }

        private function guardQuantity(event:Event):void {
            if (!playerQuantity()) return;
            if (validSelection()) {
                concealRows();
                return;
            }
            event.stopImmediatePropagation(); event.preventDefault(); cancelPlayerQuantity();
        }

        private function afterItemPress(event:Event):void {
            // FallUI's normal handler has run. Opening its quantity dialog
            // is not a transfer and should leave the rows visible.
            if (active && event.target === list && !menu.QuantityMenu_mc.opened) concealRows();
        }

        public function maintainRowPresentation():void {
            if (!active) return;
            if (waitingForRecent || status == "updating inventory" || list.entryList !== owned) {
                concealRows();
            } else if (rowsConcealedAt >= 0 && getTimer() - rowsConcealedAt >= 450) {
                // Inspect dismissal or a rejected Store may produce no update.
                revealRows();
            }
        }

        private function concealRows():void {
            // Only the FallUI row holder is hidden. List focus, headers,
            // the quantity dialog and the container side are outside it.
            if (rowHolder && rowHolder.visible) {
                if (rowsConcealedAt < 0) rowsConcealedAt = getTimer();
                rowHolder.visible = false;
            }
        }

        private function revealRows():void {
            if (rowsConcealedAt >= 0) rowHolder.visible = true;
            rowsConcealedAt = -1;
        }

        public function sourceChanged():Boolean {
            if (!active || !rawSource) return false;
            var current:Array = menu.playerListArray;
            if (current !== rawSource || current.length != rawRows.length || list.entryList !== owned) return true;
            for (var index:int = 0; index < current.length; index++) {
                var row:Object = current[index];
                if (row !== rawRows[index] || (row ? row.count : null) !== rawCounts[index]) return true;
            }
            return false;
        }

        // Movie teardown can happen while the engine is clearing the preview.
        // Remove owned event handlers here without running native UI methods.
        public function forget():void {
            if (!list) return;
            revealRows();
            removeGuards();
            active = false;
            list = null;
            rawSource = rawRows = rawCounts = null;
            owned = null;
            filter = null;
            snapshot = null;
            menu = null;
            identity = null;
            savedFilter = null;
            savedSorting = null;
            filterFactory = null;
            rowHolder = null;
            waitingForRecent = false;
        }

        private function removeGuards():void {
            list.removeEventListener("BSScrollingList::itemPress", guardPress, true);
            list.removeEventListener("BSScrollingList::itemPress", guardPress, false);
            menu.removeEventListener("BSScrollingList::itemPress", afterItemPress);
            menu.removeEventListener("QuantityMenu::quantityConfirmed", guardQuantity, true);
            menu.removeEventListener("QuantityMenu::quantityConfirmed", guardQuantity, false);
        }

        public function release(rebuild:Boolean = true):void {
            if (!active) return;
            cancelPlayerQuantity();
            // Restore current ALL copies synchronously. Native InvalidateLists may
            // be asynchronous; no actionable filtered rows may survive this step.
            var all:Array=[];
            for(var i:int=0;i<menu.playerListArray.length;i++) {
                var raw:Object=menu.playerListArray[i], copy:Object={};
                for(var key:String in raw) copy[key]=raw[key];
                copy._indexOrig=i; all.push(copy);
            }
            list.mod.modSortKey = savedSort; list.mod.modSortDesc = savedDesc;
            list.mod.modSortingCallable = savedSorting;
            savedFilter.mod.searchStr = list.filterer.mod.searchStr;
            list.filterer = savedFilter; list.entryList=all;
            list.mod.selectedIndexModNoShift=-1;
            list.InvalidateData();
            revealRows();
            active=false;
            waitingForRecent = false;
            removeGuards();
            if (rebuild) menu.InvalidateLists();
            owned=null; filter=null; snapshot=null; rowCount=0; stamp=""; retrySince=-1; status="ALL";
            rawSource = rawRows = rawCounts = null;
        }
    }
}
