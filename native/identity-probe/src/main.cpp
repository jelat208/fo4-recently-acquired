#include "PCH.h"

// Read-only player row lookup for the Transfer menu. No hooks, vtable patches,
// native item actions, background workers, serialization or saved-state changes.
namespace
{
    using Value = Scaleform::GFx::Value;
    constexpr std::uint32_t kMaxRows = 4096;
    constexpr std::uint32_t kMaxStackIDs = 64;
    std::uint32_t sequence = 0;  // UI-thread requests only; not persisted.

    // The base form connects a row to Papyrus history. The handle and stack IDs
    // describe the current menu entry and can change when the game rebuilds it.
    struct Row
    {
        std::uint32_t index{};
        std::uint32_t formID{};
        std::uint32_t handleID{};
        std::uint32_t count{};
        std::uint32_t uiCount{};
        std::vector<std::uint32_t> stackIDs;
    };

    // Scaleform can pass counts as doubles. Reject fractional or out-of-range
    // values before conversion so a bad count cannot look like a match.
    std::optional<std::uint32_t> UInt(const Value& value)
    {
        if (value.IsUInt()) return value.GetUInt();
        if (value.IsInt()) {
            const auto number = value.GetInt();
            if (number >= 0) return static_cast<std::uint32_t>(number);
            return std::nullopt;
        }
        if (value.IsNumber()) {
            const auto number = value.GetNumber();
            if (std::isfinite(number) && number >= 0 &&
                number <= std::numeric_limits<std::uint32_t>::max() && std::floor(number) == number) {
                return static_cast<std::uint32_t>(number);
            }
        }
        return std::nullopt;
    }

    void Fail(Value& reply, std::string_view reason)
    {
        reply.SetMember("ok", Value{ false });
        reply.SetMember("status", Value{ reason.data() });
        REX::INFO("READ_PLAYER_ROWS rejected: {}", reason);
    }

    bool ReadRow(RE::ContainerMenu& menu, const RE::BGSInventoryInterface& inventory,
                 std::uint32_t index, Row& result)
    {
        // This is the engine's named UI-index resolver. Never equate a Papyrus
        // inventory enumeration position with a menu index or join by text.
        const auto* entry = menu.GetInventoryItemByListIndex(false, index);
        if (!entry || entry->stackIndex.empty() || entry->stackIndex.size() > kMaxStackIDs) return false;
        const auto* item = inventory.RequestInventoryItem(entry->invHandle.id);
        if (!item || !item->object || !item->object->GetFormID()) return false;

        result.index = index;
        result.formID = item->object->GetFormID();
        result.handleID = entry->invHandle.id;
        // One displayed entry can group multiple stacks. Sum only the stacks
        // listed for this entry, even when other rows share its base form.
        std::uint64_t count = 0;
        for (const auto stackID : entry->stackIndex) {
            const auto* stack = item->GetStackByID(stackID);
            if (!stack) return false;
            count += stack->GetCount();
            if (count > std::numeric_limits<std::uint32_t>::max()) return false;
            result.stackIDs.push_back(stackID);
        }
        if (!count) return false;
        result.count = static_cast<std::uint32_t>(count);
        return true;
    }

    class ReadPlayerRows final : public Scaleform::GFx::FunctionHandler
    {
    public:
        void Call(const Params& args) override
        {
            if (!args.movie || !args.retVal) return;
            args.movie->CreateObject(args.retVal);
            auto& reply = *args.retVal;
            reply.SetMember("ok", Value{ false });
            reply.SetMember("sequence", Value{ ++sequence });

            if (args.argCount != 1 || !args.args[0].IsArray()) {
                Fail(reply, "expected current player source array"); return;
            }
            const auto rowCount = args.args[0].GetArraySize();
            if (rowCount > kMaxRows) {
                REX::INFO("READ_PLAYER_ROWS source_rows={} max_rows={}", rowCount, kMaxRows);
                Fail(reply, "probe row limit exceeded");
                return;
            }

            const auto* ui = RE::UI::GetSingleton();
            const auto menu = ui ? ui->GetMenu<RE::ContainerMenu>() : nullptr;
            // Bind this request to its actual live movie. Calls from another
            // menu cannot inspect a stale or unrelated ContainerMenu instance.
            if (!menu || !menu->OnStack() || menu->uiMovie.get() != args.movie) {
                Fail(reply, "caller is not the active container movie"); return;
            }
            REX::INFO("ROW_TOTALS native={} ui={} pending={}",
                menu->playerInv.stackedEntries.size(), rowCount, menu->playerInv.entriesInvalid);
            if (menu->playerInv.entriesInvalid) { Fail(reply, "native list pending update"); return; }
            if (menu->playerInv.stackedEntries.size() != rowCount) {
                Fail(reply, "native and UI row totals differ"); return;
            }
            const auto* inventory = RE::BGSInventoryInterface::GetSingleton();
            if (!inventory) { Fail(reply, "inventory interface unavailable"); return; }

            // Read in the order of the original player array. A filtered display
            // position would point at a different item after a sort.
            std::vector<Row> rows;
            rows.reserve(rowCount);
            bool countsMatch = true;
            for (std::uint32_t i = 0; i < rowCount; ++i) {
                Row row;
                if (!ReadRow(*menu, *inventory, i, row)) { Fail(reply, "native row could not resolve"); return; }
                Value uiRow;
                Value uiCount;
                if (!args.args[0].GetElement(i, &uiRow) || !uiRow.IsObject() ||
                    !uiRow.GetMember("count", &uiCount)) {
                    Fail(reply, "UI count unavailable"); return;
                }
                const auto expected = UInt(uiCount);
                if (!expected) { Fail(reply, "UI count is invalid"); return; }
                row.uiCount = *expected;
                countsMatch = countsMatch && row.count == row.uiCount;
                rows.push_back(std::move(row));
            }
            // Detect a changed handle/stack/count before returning any mapping.
            if (menu->playerInv.entriesInvalid || menu->playerInv.stackedEntries.size() != rowCount) {
                Fail(reply, "native list changed during read"); return;
            }
            for (const auto& row : rows) {
                Row after;
                if (!ReadRow(*menu, *inventory, row.index, after) || after.formID != row.formID ||
                    after.handleID != row.handleID || after.count != row.count || after.stackIDs != row.stackIDs) {
                    Fail(reply, "native row changed during read"); return;
                }
            }

            // Return both counts for diagnostics. The movie must check ok before
            // using any of these identities to build the filtered list.
            Value array;
            args.movie->CreateArray(&array);
            for (const auto& row : rows) {
                Value data;
                Value stacks;
                args.movie->CreateObject(&data);
                args.movie->CreateArray(&stacks);
                data.SetMember("index", Value{ row.index });
                data.SetMember("baseID", Value{ row.formID });
                data.SetMember("handleID", Value{ row.handleID });
                data.SetMember("count", Value{ row.count });
                data.SetMember("uiCount", Value{ row.uiCount });
                for (const auto id : row.stackIDs) stacks.PushBack(Value{ id });
                data.SetMember("stackIDs", stacks);
                array.PushBack(data);
            }
            reply.SetMember("rows", array);
            reply.SetMember("ok", Value{ countsMatch });
            reply.SetMember("status", Value{ countsMatch ? "read only: counts match" : "read only: count mismatch" });
            REX::INFO("READ_PLAYER_ROWS rows={} counts_match={}", rowCount, countsMatch);
        }
    };

    bool Register(Scaleform::GFx::Movie* movie, Value* plugin)
    {
        if (!movie || !plugin || !plugin->IsObject()) return false;
        Value function;
        // Balance our initial reference; the movie/function keeps its own.
        // The handler retains no game pointers between calls.
        const auto handler = Scaleform::make_shared<ReadPlayerRows>();
        movie->CreateFunction(&function, handler.get());
        return plugin->SetMember("ReadPlayerRows", function);
    }
}

// The helper reads engine structures directly. Address Library resolves
// functions but cannot adjust field offsets for another game version.
F4SE_PLUGIN_VERSION = []() noexcept {
    F4SE::PluginVersionData version{};
    version.PluginVersion({ 0, 1, 1, 0 });
    version.PluginName("NewInventoryIdentityProbe");
    version.AuthorName("NEW Inventory development");
    version.UsesSigScanning(false);
    version.UsesAddressLibrary(true);
    version.HasNoStructUse(false);
    version.IsLayoutDependent(true);
    version.CompatibleVersions({ F4SE::RUNTIME_1_11_240 });
    version.MinimumRequiredXSEVersion({ 0, 7, 9, 0 });
    return version;
}();

F4SE_PLUGIN_LOAD(const F4SE::LoadInterface* loader)
{
    if (!loader || loader->IsEditor() || loader->RuntimeVersion() != F4SE::RUNTIME_1_11_240) return false;
    F4SE::Init(loader, { .logName = "NewInventoryIdentityProbe", .hook = false });
    const auto* scaleform = F4SE::GetScaleformInterface();
    if (!scaleform || !scaleform->Register("NewInventoryIdentityProbe", Register)) return false;
    REX::INFO("Registered read-only identity probe; runtime 1.11.240 only; filtering disabled");
    return true;
}
