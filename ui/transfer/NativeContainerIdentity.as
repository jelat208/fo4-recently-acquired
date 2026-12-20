package {
    // Staged client for the existing read-only 0.1 helper protocol. It does not
    // write source rows or equate native handles with acquisition history IDs.
    public class NativeContainerIdentity {
        public var status:String = "waiting";
        public var retryable:Boolean=false;
        private static const MAX_ROWS:uint = 4096;
        private var menu:Object;
        private var reader:Function;
        public function NativeContainerIdentity(owner:Object, read:Function) { menu=owner; reader=read; }

        private function reject(reason:String, retry:Boolean=false):Object { status=reason; retryable=retry; return null; }
        private function uintValue(value:*, positive:Boolean=false):Boolean {
            return typeof value == "number" && isFinite(Number(value)) && Number(value)>= (positive?1:0) &&
                Number(value)<=4294967295 && Math.floor(Number(value))==Number(value);
        }
        private function sourceFacts(source:Array):Array {
            var facts:Array=[];
            for each(var row:Object in source) {
                if(!row || row._virtual || !uintValue(row.count,true)) return null;
                facts.push({object:row,count:row.count,text:row.text,equip:row.equipState,favorite:row.favorite});
            }
            return facts;
        }
        private function unchanged(source:Array, facts:Array):Boolean {
            if(menu.playerListArray!==source || source.length!=facts.length) return false;
            for(var i:int=0;i<facts.length;i++) {
                var row:Object=source[i], fact:Object=facts[i];
                if(row!==fact.object || row.count!==fact.count || row.text!==fact.text ||
                    row.equipState!==fact.equip || row.favorite!==fact.favorite) return false;
            }
            return true;
        }
        public function capture():Object {
            retryable=false;
            if(!reader || !menu || !(menu.playerListArray is Array)) return reject("native helper unavailable");
            var source:Array=menu.playerListArray;
            if(source.length>MAX_ROWS) return reject("native probe row limit exceeded (" +
                source.length + " rows, limit " + MAX_ROWS + ")");
            var facts:Array=sourceFacts(source);
            if(!facts) return reject("source row is unsupported");
            var reply:Object;
            try { reply=reader(source); }
            catch(error:Error) { return reject("native lookup failed"); }
            if(!unchanged(source,facts)) return reject("source changed during lookup",true);
            if(!reply || reply.ok!==true || !(reply.rows is Array)) {
                var reason:String=reply && reply.status ? String(reply.status) : "native lookup not ready";
                var temporary:Boolean=["native list pending update","native and UI row totals differ",
                    "native list changed during read","native row changed during read","read only: count mismatch"].indexOf(reason)>=0;
                return reject(reason,temporary);
            }
            var incoming:Array=reply.rows;
            if(incoming.length!=source.length) return reject("native row total mismatch",true);
            var rows:Array=[], used:Object={}, stamp:String=String(source.length);
            for(var i:int=0;i<incoming.length;i++) {
                var entry:Object=incoming[i];
                if(!entry || !uintValue(entry.index) || entry.index!==i || !uintValue(entry.baseID,true) ||
                    !uintValue(entry.handleID) || !uintValue(entry.count,true) || !uintValue(entry.uiCount,true) ||
                    entry.count!==source[i].count || entry.uiCount!==source[i].count ||
                    !(entry.stackIDs is Array) || entry.stackIDs.length<1 || entry.stackIDs.length>64)
                    return reject("native row identity mismatch");
                if(source[i].formID!==undefined && uintValue(source[i].formID,true) &&
                    Number(source[i].formID)!==Number(entry.baseID)) return reject("source form identity conflict");
                var stacks:Array=[];
                for each(var stack:* in entry.stackIDs) {
                    if(!uintValue(stack) || Number(stack)>65535) return reject("invalid native stack ID");
                    var pair:String=uint(entry.handleID)+":"+uint(stack);
                    if(used[pair]) return reject("overlapping native stack groups");
                    used[pair]=true; stacks.push(uint(stack));
                }
                var copy:Object={index:i,baseID:uint(entry.baseID),handleID:uint(entry.handleID),
                    count:uint(entry.count),stackIDs:stacks,source:source[i],sourceText:facts[i].text};
                rows.push(copy);
                stamp+="|"+i+":"+copy.baseID+":"+copy.handleID+":"+copy.count+":"+stacks.join(",");
            }
            status="verified snapshot";
            return {source:source,rows:rows,stamp:stamp};
        }
        public function matches(expected:Object):Boolean {
            if(!expected || !uintValue(expected.index)) return false;
            var snapshot:Object=capture();
            if(!snapshot || expected.index>=snapshot.rows.length) return false;
            var current:Object=snapshot.rows[int(expected.index)];
            return current.source===expected.source && current.sourceText===expected.sourceText &&
                current.baseID===expected.baseID && current.handleID===expected.handleID &&
                current.count===expected.count && current.stackIDs.join(",")===expected.stackIDs.join(",");
        }
    }
}
