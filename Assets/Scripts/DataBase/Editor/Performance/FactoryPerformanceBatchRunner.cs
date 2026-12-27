using System;
using System.IO;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;

public static class FactoryPerformanceBatchRunner
{
    private const string SceneArgument = "-factoryPerformanceScene";
    private const string SharedSubScenePath =
        "Assets/Scenes/Stage3EntitiesSubscene.unity";

    public static void ReimportSubSceneAndRun()
    {
        if (!Application.isBatchMode) throw new InvalidOperationException("Batch only.");
        Debug.Log(
            "[ECS Performance] Force reimporting shared SubScene: " +
            SharedSubScenePath);
        AssetDatabase.ImportAsset(
            SharedSubScenePath,
            ImportAssetOptions.ForceSynchronousImport |
            ImportAssetOptions.ForceUpdate);
        Run();
    }

    public static void Run()
    {
        if (!Application.isBatchMode) throw new InvalidOperationException("Batch only.");
        try
        {
            string[] arguments = Environment.GetCommandLineArgs();
            string sceneName = ReadArgument(arguments, SceneArgument);
            if (string.IsNullOrEmpty(sceneName))
            {
                throw new ArgumentException(
                    "Missing " + SceneArgument + " <scene-name>.");
            }

            string scenePath = Path.Combine(
                    "Assets",
                    "Scenes",
                    "Performance",
                    sceneName + ".unity")
                .Replace('\\', '/');
            if (!File.Exists(scenePath))
            {
                throw new FileNotFoundException(
                    "Performance scene not found.",
                    scenePath);
            }

            Debug.Log(
                "[ECS Performance] Opening batch scene: " + scenePath);
            EditorSceneManager.OpenScene(scenePath, OpenSceneMode.Single);
            EditorApplication.delayCall += EnterPlayMode;
        }
        catch (Exception exception)
        {
            Debug.LogException(exception);
            if (Application.isBatchMode) EditorApplication.Exit(2);
        }
    }

    private static void EnterPlayMode()
    {
        Debug.Log("[ECS Performance] Entering Play Mode for capture.");
        EditorApplication.isPlaying = true;
    }

    private static string ReadArgument(string[] arguments, string name)
    {
        int index = Array.IndexOf(arguments, name);
        return index >= 0 && index + 1 < arguments.Length
            ? arguments[index + 1]
            : null;
    }
}

// Use a temporary Play Mode start scene. Never replace the user's edit-mode layout.
[InitializeOnLoad]
internal static class FactoryPerformanceSession
{
    private const string Key = FactoryPerformanceMetricsCapture.SessionKey;
    private const string RequestFile = "Temp/FactoryPerformance.request.json";
    private static string id;
    private static double deadline;

    static FactoryPerformanceSession()
    {
        id = SessionState.GetString(Key + ".id", "");
        double.TryParse(SessionState.GetString(Key + ".deadline", ""),
            System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out deadline);
        EditorApplication.playModeStateChanged += state =>
        {
            if (state == PlayModeStateChange.EnteredEditMode) Finish();
        };
        EditorApplication.update += Watch;
    }

    [MenuItem("Tools/Factory/Run Pending Capture")]
    private static void Begin()
    {
        if (!File.Exists(RequestFile) || !string.IsNullOrEmpty(id)) return;
        if ((DateTime.UtcNow - File.GetLastWriteTimeUtc(RequestFile)).TotalSeconds > 120)
            throw new InvalidOperationException("Expired capture request.");
        string json = File.ReadAllText(RequestFile);
        File.Delete(RequestFile);
        var request = JsonUtility.FromJson<FactoryPerformanceMetricsCapture.Request>(json);
        if (!Guid.TryParseExact(request.id, "N", out _)) return;
        var scene = AssetDatabase.LoadAssetAtPath<SceneAsset>(
            "Assets/Scenes/Performance/" + request.scene + ".unity");
        if (Application.isBatchMode || EditorApplication.isPlayingOrWillChangePlaymode ||
            EditorApplication.isCompiling || EditorApplication.isUpdating || !scene ||
            UnityEditor.SceneManagement.PrefabStageUtility.GetCurrentPrefabStage() != null ||
            request.timeout < 1 || request.scene != scene.name)
        {
            Signal(request.id, "Rejected: busy, invalid scene or Prefab Mode");
            return;
        }
        for (int i = 0; i < UnityEngine.SceneManagement.SceneManager.sceneCount; i++)
        {
            var open = UnityEngine.SceneManagement.SceneManager.GetSceneAt(i);
            if (open.isDirty || string.IsNullOrEmpty(open.path))
            {
                Signal(request.id, "Rejected: unsaved scene");
                return;
            }
        }
        id = request.id;
        SessionState.SetString(Key + ".id", id);
        SessionState.SetString(Key + ".previous", AssetDatabase.GetAssetPath(EditorSceneManager.playModeStartScene) ?? "");
        SessionState.SetBool(Key + ".complete", false);
        deadline = EditorApplication.timeSinceStartup + request.timeout;
        SessionState.SetString(Key + ".deadline", deadline.ToString("R", System.Globalization.CultureInfo.InvariantCulture));
        SessionState.SetString(Key, json);
        try
        {
            EditorSceneManager.playModeStartScene = scene;
            EditorApplication.isPlaying = true;
        }
        catch
        {
            Finish();
            throw;
        }
    }

    private static void Watch()
    {
        if (string.IsNullOrEmpty(id) || EditorApplication.timeSinceStartup < deadline) return;
        if (EditorApplication.isPlayingOrWillChangePlaymode) EditorApplication.isPlaying = false;
        else Finish();
    }

    private static void Finish()
    {
        if (string.IsNullOrEmpty(id)) return;
        string previous = SessionState.GetString(Key + ".previous", "");
        EditorSceneManager.playModeStartScene = string.IsNullOrEmpty(previous)
            ? null : AssetDatabase.LoadAssetAtPath<SceneAsset>(previous);
        string finished = id;
        id = "";
        SessionState.EraseString(Key);
        SessionState.EraseString(Key + ".id");
        Signal(finished, SessionState.GetBool(Key + ".complete", false)
            ? "complete" : "Capture interrupted or timed out");
    }

    private static void Signal(string run, string result)
    {
        string path = "Temp/FactoryPerformance-" + run;
        File.WriteAllText(path + ".tmp", result);
        File.Move(path + ".tmp", path + ".done");
    }
}
