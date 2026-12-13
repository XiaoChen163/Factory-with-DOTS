using Unity.Entities;

public struct Health : IComponentData
{
    public int Current;
    public int Maximum;
}

public enum ZeroHealthOutcome : byte { Death, Disable }
public enum VitalState : byte { Active, Dead, Disabled }
public enum DamageType : byte { Kinetic }
public enum HealthRequestKind : byte { Damage, Heal, Respawn }

public struct HealthPolicy : IComponentData { public ZeroHealthOutcome OnZero; }
public struct VitalStatus : IComponentData { public VitalState Value; }

// One entity may survive multiple lives. Respawn advances this counter.
public struct LifeGeneration : IComponentData { public uint Value; }

public struct CombatFaction : IComponentData { public uint Value; }
public struct DamageTargetOwner : IComponentData { public Entity Value; }

public struct DamageSource : IComponentData
{
    public int Amount;
    public DamageType Type;
    public Entity Instigator;
    public ItemId SourceItemId;
    public uint FactionSnapshot;
}

public struct PendingVitalTransition : IComponentData
{
    public LifeGeneration Generation;
    public VitalState Outcome;
    public ulong GeneratedTick;
    public ulong EffectiveTick;
    public ulong Sequence; // Zero means no pending transition.
}

public struct HealthInitialization : IComponentData
{
    public int Maximum;
    public ZeroHealthOutcome OnZero;
    public uint Faction;
}

public struct HealthRequest
{
    public HealthRequestKind Kind;
    public Entity Target;
    public LifeGeneration TargetGeneration;
    public int Amount;
    public DamageType DamageType;
    public Entity Instigator;
    public Entity SourceEntity;
    public ItemId SourceItemId;
    public uint SourceFactionSnapshot;
    public ulong SourceStableId;
    public ulong RequestId;
    public ulong GeneratedTick;
    public ulong ExecuteTick;
}

// Jobs append damage stamped K/K (other requests K/K+1). Play back using
// EndFixedStepSimulation ECB; HealthRequestFlushSystem consumes in the same fixed tick.
public struct HealthRequestInbox : IBufferElementData { public HealthRequest Value; }
public struct CombatClock : IComponentData { public ulong Tick; }

public enum HealthFailure : byte
{
    None, InvalidAmount, InvalidRequest, QueueFull, Duplicate,
    TargetMissing, IdentityMismatch, InvalidHealth, StateNotAllowed,
    FriendlyFire, GenerationExhausted, NoEffect
}

public enum HealthEventKind : byte
{
    RequestResolved, Death, Disabled, Respawned, TransitionDiscarded
}

public struct HealthEvent
{
    public ulong Sequence;
    public HealthEventKind Kind;
    public HealthRequest Request;
    public Entity Target;
    public LifeGeneration Generation;
    public ulong GeneratedTick;
    public ulong EffectiveTick;
    public ulong TransitionSequence;
    public HealthFailure Failure;
    public int PreviousHealth;
    public int CurrentHealth;
    public int ActualAmount;
}

public struct HealthSnapshot
{
    public LifeGeneration Generation;
    public Health Health;
    public VitalState State;
    public bool HasPendingTransition;
    public ulong Tick;
}

public static class VitalActivity
{
    // Pending zero health remains Active. Never gate simulation on Health.Current.
    public static bool CanAct(VitalState state) => state == VitalState.Active;
}
