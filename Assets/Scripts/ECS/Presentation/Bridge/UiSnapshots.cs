using Unity.Entities;
using System;
using Unity.Mathematics;

public enum UiDockRegion : byte
{
    Left,
    Right,
    Bottom,
    Overlay
}

public enum UiWindowId : byte
{
    Building,
    Backpack,
    BuildCatalog,
    RecipePicker
}

public enum UiSlotAccess : byte
{
    ReadOnly,
    Insert,
    Extract,
    InsertAndExtract
}

public readonly struct ItemSlotSnapshot
{
    public ItemSlotSnapshot(
        ushort slotIndex,
        ItemId itemId,
        ushort count,
        ushort capacity,
        ItemId acceptedItemId,
        UiSlotAccess access,
        ushort outputPortNumber = 0)
    {
        SlotIndex = slotIndex;
        ItemId = itemId;
        Count = count;
        Capacity = capacity;
        AcceptedItemId = acceptedItemId;
        Access = access;
        OutputPortNumber = outputPortNumber;
    }

    public ushort SlotIndex { get; }
    public ItemId ItemId { get; }
    public ushort Count { get; }
    public ushort Capacity { get; }
    public ItemId AcceptedItemId { get; }
    public UiSlotAccess Access { get; }
    public ushort OutputPortNumber { get; }
}

public sealed class InventorySnapshot
{
    public InventorySnapshot(
        Entity player,
        uint revision,
        ItemSlotSnapshot[] slots,
        bool isAvailable = true)
    {
        Player = player;
        Revision = revision;
        Slots = slots ?? Array.Empty<ItemSlotSnapshot>();
        IsAvailable = isAvailable;
    }

    public Entity Player { get; }
    public uint Revision { get; }
    public ItemSlotSnapshot[] Slots { get; }
    public bool IsAvailable { get; }
}

public sealed class ProcessorSnapshot
{
    public RecipeId SelectedRecipeId { get; set; }
    public ItemProcessStatus Status { get; set; }
    public float Progress01 { get; set; }
    public uint InventoryRevision { get; set; }
    public ItemSlotSnapshot[] Inputs { get; set; } =
        Array.Empty<ItemSlotSnapshot>();
    public ItemSlotSnapshot[] Outputs { get; set; } =
        Array.Empty<ItemSlotSnapshot>();
    public RecipeId[] AvailableRecipes { get; set; } =
        Array.Empty<RecipeId>();
}

public sealed class BuildingSnapshot
{
    public Entity Building { get; set; }
    public BuildingDefinitionId BuildingDefinitionId { get; set; }
    public BuildingKind Kind { get; set; }
    public uint Revision { get; set; }
    public bool IsAvailable { get; set; }
    public GridCell GridCell { get; set; }
    public ProcessorSnapshot Processor { get; set; }
    public ItemSlotSnapshot[] StorageSlots { get; set; } =
        Array.Empty<ItemSlotSnapshot>();
}

public readonly struct BuildCatalogSnapshot
{
    public BuildCatalogSnapshot(BuildingDefinitionId[] levels)
    {
        Definitions = levels ?? Array.Empty<BuildingDefinitionId>();
    }

    public BuildingDefinitionId[] Definitions { get; }
}
