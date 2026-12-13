using Unity.Entities;

public struct PlayerTag : IComponentData { }
public struct LocalPlayerTag : IComponentData { }

public struct PlayerInventory : IComponentData
{
    public ushort SlotCount;
    public uint Revision;
}
