using NUnit.Framework;
using Unity.Entities;

namespace Factory.Tests
{
    public sealed class UiCommandTests : FactoryWorldFixture
    {
        public override void TearDownWorld()
        {
            PlayerCommandRuntimeServices.Detach(TestWorld);
            base.TearDownWorld();
        }

        [Test]
        public void Bus_AssignsMonotonicHeaders_AndIngressIsolatesPlayers()
        {
            Entity first = CreatePlayer();
            Entity second = CreatePlayer();
            PlayerCommandMailbox mailbox =
                PlayerCommandRuntimeServices.GetOrCreateMailbox(TestWorld);
            PlayerCommandBus secondBus = new(second, mailbox);
            PlayerCommandBus firstBus = new(first, mailbox);

            ulong firstRequest = firstBus.Submit(new RecipeSelectionCommand
            {
                Recipe = new RecipeId { Value = 3 }
            });
            ulong secondRequest = firstBus.Submit(new MoveItemPlayerCommand
            {
                ExpectedItemType = new ItemId { Value = 1 },
                Amount = 1
            });
            secondBus.Submit(new RecipeSelectionCommand
            {
                Recipe = new RecipeId { Value = 8 }
            });

            UpdateSystem(GetOrCreateManagedSystem<PlayerCommandIngressSystem>());

            RecipeSelectionCommand firstRecipe =
                EntityManager.GetBuffer<RecipeSelectionCommand>(first)[0];
            MoveItemPlayerCommand firstMove =
                EntityManager.GetBuffer<MoveItemPlayerCommand>(first)[0];
            RecipeSelectionCommand secondRecipe =
                EntityManager.GetBuffer<RecipeSelectionCommand>(second)[0];
            Assert.That(firstRequest, Is.EqualTo(1));
            Assert.That(secondRequest, Is.EqualTo(2));
            Assert.That(firstRecipe.Header.ClientSequence, Is.EqualTo(1));
            Assert.That(firstMove.Header.ClientSequence, Is.EqualTo(2));
            Assert.That(firstRecipe.Header.Player, Is.EqualTo(first));
            Assert.That(secondRecipe.Header.Player, Is.EqualTo(second));
            Assert.That(secondRecipe.Recipe.Value, Is.EqualTo(8));
        }

        [Test]
        public void RuntimeServices_SharesSequenceAcrossUiAndBuildEntryPoints()
        {
            Entity player = CreatePlayer();
            PlayerCommandBus uiEntry =
                PlayerCommandRuntimeServices.GetOrCreateBus(TestWorld, player);
            PlayerCommandBus buildEntry =
                PlayerCommandRuntimeServices.GetOrCreateBus(TestWorld, player);

            uiEntry.Submit(new RecipeSelectionCommand());
            buildEntry.Submit(new GridBuildPlayerCommand());
            UpdateSystem(GetOrCreateManagedSystem<PlayerCommandIngressSystem>());

            Entity entity = EntityManager.CreateEntityQuery(
                ComponentType.ReadOnly<PlayerTag>()).GetSingletonEntity();
            Assert.That(EntityManager.GetBuffer<RecipeSelectionCommand>(entity)[0]
                .Header.ClientSequence, Is.EqualTo(1));
            Assert.That(EntityManager.GetBuffer<GridBuildPlayerCommand>(entity)[0]
                .Header.ClientSequence, Is.EqualTo(2));
            Assert.That(uiEntry, Is.SameAs(buildEntry));
        }

        [Test]
        public void Ingress_RejectsDuplicateSequence_AndReturnsOnlyToOwningPlayer()
        {
            Entity player = CreatePlayer();
            EntityManager.AddComponentData(player, new PlayerCommandSequenceState
            {
                LastAcceptedSequence = 4
            });
            PlayerCommandMailbox mailbox =
                PlayerCommandRuntimeServices.GetOrCreateMailbox(TestWorld);
            PlayerCommandBus ownerBus = new(player, mailbox);
            PlayerCommandBus otherBus = new(CreatePlayer(), mailbox);
            PlayerCommandResult? ownerResult = null;
            PlayerCommandResult? otherResult = null;
            ownerBus.ResultReceived += value => ownerResult = value;
            otherBus.ResultReceived += value => otherResult = value;
            ownerBus.Submit(new RecipeSelectionCommand());

            UpdateSystem(GetOrCreateManagedSystem<PlayerCommandIngressSystem>());
            otherBus.PumpResults();
            ownerBus.PumpResults();

            Assert.That(otherResult.HasValue, Is.False);
            Assert.That(ownerResult.HasValue, Is.True);
            Assert.That(ownerResult.Value.FailureReason,
                Is.EqualTo(PlayerCommandFailureReason.SequenceDuplicate));
            Assert.That(EntityManager.GetBuffer<RecipeSelectionCommand>(player).Length, Is.Zero);
        }

        [Test]
        public void Ingress_RejectsDestroyedPlayerWithoutRoutingToReplacement()
        {
            Entity original = CreatePlayer();
            var bus = PlayerCommandRuntimeServices.GetOrCreateBus(TestWorld, original);
            PlayerCommandResult? response = null;
            bus.ResultReceived += value => response = value;
            bus.Submit(new RecipeSelectionCommand());
            EntityManager.DestroyEntity(original);
            Entity replacement = CreatePlayer();

            UpdateSystem(GetOrCreateManagedSystem<PlayerCommandIngressSystem>());
            bus.PumpResults();

            Assert.That(response?.FailureReason, Is.EqualTo(PlayerCommandFailureReason.PlayerNotFound));
            Assert.That(EntityManager.HasBuffer<RecipeSelectionCommand>(replacement), Is.False);
        }

        [Test]
        public void DragPrediction_RejectsOutputAndWrongRecipeInput()
        {
            ItemSlotSnapshot iron = new(0, new ItemId { Value = 1 }, 5, 64,
                default, UiSlotAccess.InsertAndExtract);
            ItemSlotSnapshot emptyInventory = new(1, default, 0, 0,
                default, UiSlotAccess.InsertAndExtract);
            ItemSlotSnapshot wrongInput = new(0, default, 0, 64,
                new ItemId { Value = 2 }, UiSlotAccess.Insert);
            ItemSlotSnapshot output = new(0, default, 0, 64,
                new ItemId { Value = 1 }, UiSlotAccess.Extract);

            Assert.That(ItemDragController.CanDrop(iron, emptyInventory), Is.True);
            Assert.That(ItemDragController.CanDrop(iron, wrongInput), Is.False);
            Assert.That(ItemDragController.CanDrop(iron, output), Is.False);
        }

        private Entity CreatePlayer()
        {
            Entity entity = EntityManager.CreateEntity();
            EntityManager.AddComponent<PlayerTag>(entity);
            return entity;
        }
    }
}
