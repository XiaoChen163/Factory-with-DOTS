# 工厂地图编辑器实施计划

2026-12-29 · 待实施 · 对应[总计划 A02、A06](Future-Plan-2.md)，配套[AI 导航网格计划](AI-Navigation-Plan.md)。

目标是让关卡设计师在 Unity Scene View 里预建工厂。进入游戏后，玩家能继续操作、扩建和拆除这些建筑。首个交付样例是 [AIWhitebox](../Guide/AIWhitebox.md) 的人造区域。

阶段编号表示建议顺序。实施中可以拆分、合并或调整优先级。每阶段结束时记录实测结果、未通过项和下一步调整。涉及布局格式、坐标或碰撞语义的变化，同步更新两份计划及对应测试。

## 设计边界

- 遵守[美术资产约定](Art-Assets-List.md)。自然地形、岩石和植被可自由布置。平台、桥面和工业墙体由地基搭建，围栏和掩体走有占格、依附地基的装饰建筑定义。玩家基地和敌方前哨共用规则。
- 复用 Scene View。用 EditorTool 处理编辑操作，UI Toolkit 窗口展示建筑库，Overlay 显示层级和开关，Inspector 编辑选中项。退出工具后恢复 Unity 原生操作。
- 布局资产保存局部整数格数据，SubScene 中的布局实例保存网格原点与四向旋转。预览、导航烘焙和 ECS 初始化读取同一份展开结果。FBX 仅提供视觉模型。
- 按[简版计划](Future-Plan-2-Simple.md)的白盒目标，首版覆盖地基、坡道、普通设备、设备初始配方及白盒所需的装饰建筑。复杂物流绘制和初始库存放到基础流程稳定后。

## M1 · 先定义布局与坐标

1. 对照 [GridDefinitionAuthoring](../../Assets/Scripts/ECS/Authoring/World/GridDefinitionAuthoring.cs) 和 [EcsGridUtility](../../Assets/Scripts/ECS/Data/World/EcsGridComponents.cs)，设计带格式版本的 FactoryLayoutAsset 和场景实例 FactoryLayoutAuthoring。记录布局项标识、地基区域与材质、坡道、建筑定义键、锚点和四向旋转。运行时按数据库解析定义，不持久化 Entity 或数组下标。
2. 所有布局实例展开到同一个 WorldGridConfig。格位使用整数 X、Level、Z，Level 指平地基顶面。模型中心允许落在半格。旋转同步变换占格、端口和坡向。坡道沿用 [GridHeight](../../Assets/Scripts/ECS/Data/World/RampComponents.cs) 的每层 8 单位及每格升降 2、4、8 单位。
3. 准备一个可手填的小布局，包含两层平台、一个转向设备、一段坡道和一个无效样例。把展开后的格位、几何来源、阻挡规则与变更标识交给导航 N1。

**通过条件**　保存重开后展开结果一致。负坐标、非零原点、非矩形占地和四次旋转可复现。缺失建筑定义、跨实例重叠能定位到实例和具体格位。

## M2 · 先打通运行时生成

1. 用 Baker 将布局转换为初始数据。参考 [性能场景初始化](../../Assets/Scripts/ECS/Performance/FactoryPerformanceScenarioBootstrap.cs)，等待唯一网格、目录、地基和占用索引就绪，再依次提交地基区域、坡道、建筑。复用 [GridBuildCommandSystem](../../Assets/Scripts/ECS/Systems/Construction/GridBuildCommandSystem.cs)，保留已有空场景和矩形初始化方式，避免同一地基重复生成。
2. 给初始化批次分配请求标识，在下一批清空结果前逐条核对 GridBuildResult。失败时报告布局项、坐标及原因，阻止未完成的关卡进入正常模拟。明确重载时的清理和重试流程。
3. 等待占格索引、碰撞块及物理世界更新，再开放交互。检查 [PlayerSpawnFoundation](../../Assets/Scripts/ECS/Presentation/Player/PlayerSpawnFoundation.cs) 的自动铺地行为，避免在预制关卡填平缺口。区分新游戏初始化和将来的存档恢复入口。

**通过条件**　同一建筑用预制和玩家建造两种方式生成，核对占格、端口、视觉、碰撞代理和生产组件。可拆除重建，重进 Play Mode 不重复，未配置阻挡的建筑不额外挡路。此阶段独立于导航验收。

## M3 · 在 Scene View 绘制地基和坡道

1. 增加布局选择、层级切换、网格显示、单格笔刷、矩形铺设、擦除和坡道旋转。支持按选定层编辑及命中已有表面，保留相机漫游操作。
2. 复用 [放置锚点解析](../../Assets/Scripts/ECS/Presentation/Construction/GridBuildPlacementResolver.cs) 和 [地基合并算法](../../Assets/Scripts/ECS/Systems/World/FoundationGeometryUtility.cs)。按受影响分块更新预览，支持隐藏上层。临时模型不写入场景，不参与重复烘焙。
3. 一次拖绘对应一次 Undo。支持重做、取消、保存提示和脚本重载后的预览重建。共享布局编辑时提示影响范围，提供复制为独立资产的操作。

**通过条件**　可从空布局绘制跨块墙体、多层平台及连续坡道。撤销、重做、保存、重开后与运行时顶面和接缝一致，Hierarchy 不随地基格数逐格增长。

## M4 · 建筑面板与合法性检查

1. 从 [BuildingDatabase](../../Assets/Data/BuildingDatabase.asset) 读取分类、图标和定义。支持拖入、点击连续放置、旋转、框选、移动、删除。显示占格、端口和[碰撞代理](../../Assets/Scripts/ECS/Authoring/Construction/FactoryBuildingColliders.cs)。
2. 提取游戏和编辑器可共用的占格、支撑、坡道冲突及方向判定。编辑器使用合并后的布局索引，运行时由正式建造系统最终校验。跨层净空与自然地形穿插先给出可定位的警告。
3. 为缺失的围栏、掩体补齐最小装饰建筑定义及放置路径，验证占格、支撑、阻挡和拆除，不生成生产或物流组件。正式内容扩充归 A06。
4. Inspector 允许给生产设备指定兼容的初始配方。保存配方定义键，在建筑创建成功后按布局项标识找到对应实体，复用现有配方校验。验收两台同型机器分别配置、重载后不串配方，非法组合在编辑时提示。

**通过条件**　缺地基、重复占格、跨实例冲突和非法坡道均有明确反馈。旋转设备后预览与实际端口、碰撞一致。删除支撑时与游戏内规则一致。

## M5 · 迁移白盒并交付导航几何

1. 保留自然地表、岩石、相机及 00–09 测试语义。将 [Geometry 子场景](../../Assets/Scenes/AIWhitebox/Geometry.unity) 中的静态平台、墙体、桥梁、掩体替换为布局。检查原尺寸与格位，重排无法对齐的部分。原桥坡每 6 格升 4 层，可试用每 8 格升 4 层的半坡，预留平台并相应移动标记。
2. 给导航 N2 提供合并地基盒、坡道表面、建筑代理、世界变换及来源标识。清除旧人造代理的渲染、碰撞和导航贡献。保留无碰撞的测试标记。
3. 更新白盒使用说明、截图和重烘焙步骤。迁移完成后再切换默认测试样例。

**通过条件**　从关闭编辑工具的状态打开关卡并运行，能生成完整工厂和 DOTS 碰撞体。抽查地基、墙、桥面、坡道、掩体均有正式数据来源。与 N2 联合复验 10 条路线。

## M6 · 后续扩展与回归

按制作需要增加模块复用、整组复制、传送带路径、垂直物流及初始库存、阵营。先测真实布局的打开、拖绘、序列化和首次生成耗时，再决定是否细分资产或分帧初始化。

每阶段补充 EditMode 的坐标与规则用例、PlayMode 的生成和碰撞用例。重点回归 FoundationPlacementTests、RampPlacementTests、ImportedBuildingPhysicsPlayModeTests。交付前运行 `./Tools/FactoryTest.ps1 All`，另在 Scene View 手动完成一次绘制、撤销、重开、运行、拆除的完整流程。
