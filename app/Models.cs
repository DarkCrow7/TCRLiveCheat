using System.Text.Json.Serialization;
using System.Text.RegularExpressions;

namespace TCRLiveMenu;

public sealed class LiveState
{
    [JsonPropertyName("connected")] public bool Connected { get; set; }
    [JsonPropertyName("inGlobalMap")] public bool InGlobalMap { get; set; }
    [JsonPropertyName("timestamp")] public long Timestamp { get; set; }
    [JsonPropertyName("worldName")] public string WorldName { get; set; } = "";
    [JsonPropertyName("playerFaction")] public string PlayerFaction { get; set; } = "";
    [JsonPropertyName("playerSide")] public double PlayerSide { get; set; }
    [JsonPropertyName("daysPassed")] public double DaysPassed { get; set; }
    [JsonPropertyName("politicPoints")] public double PoliticPoints { get; set; }
    [JsonPropertyName("stabilityPoints")] public double StabilityPoints { get; set; }
    [JsonPropertyName("authorityPoints")] public double AuthorityPoints { get; set; }
    [JsonPropertyName("dictatorship")] public double Dictatorship { get; set; }
    [JsonPropertyName("activeResearch")] public TimedRef? ActiveResearch { get; set; }
    [JsonPropertyName("activeLaw")] public TimedRef? ActiveLaw { get; set; }
    [JsonPropertyName("cities")] public List<CityState> Cities { get; set; } = [];
    [JsonPropertyName("catalog")] public List<string> Catalog { get; set; } = [];
    [JsonPropertyName("combat")] public CombatState? Combat { get; set; }
    [JsonPropertyName("lastCmdId")] public string LastCmdId { get; set; } = "";
    [JsonPropertyName("lastCmdMsg")] public string LastCmdMsg { get; set; } = "";
}

public sealed class TimedRef
{
    [JsonPropertyName("name")] public string Name { get; set; } = "";
    [JsonPropertyName("hours")] public double Hours { get; set; }
}

public sealed class CityState
{
    [JsonPropertyName("mapName")] public string MapName { get; set; } = "";
    [JsonPropertyName("displayName")] public string DisplayName { get; set; } = "";
    [JsonPropertyName("isCapital")] public bool IsCapital { get; set; }
    [JsonPropertyName("population")] public double Population { get; set; }
    [JsonPropertyName("reservistsCount")] public double ReservistsCount { get; set; }
    [JsonPropertyName("happiness")] public double Happiness { get; set; }
    [JsonPropertyName("hunger")] public double Hunger { get; set; }
    [JsonPropertyName("cargo")] public Dictionary<string, double> Cargo { get; set; } = new(StringComparer.OrdinalIgnoreCase);
    [JsonPropertyName("constructions")] public List<ConstructionJob> Constructions { get; set; } = [];
    [JsonPropertyName("productions")] public List<ProductionJob> Productions { get; set; } = [];
}

public sealed class ConstructionJob
{
    [JsonPropertyName("index")] public int Index { get; set; }
    [JsonPropertyName("name")] public string Name { get; set; } = "";
    [JsonPropertyName("hours")] public double Hours { get; set; }
}

public sealed class ProductionJob
{
    [JsonPropertyName("index")] public int Index { get; set; }
    [JsonPropertyName("facility")] public string Facility { get; set; } = "";
    [JsonPropertyName("item")] public string Item { get; set; } = "";
    [JsonPropertyName("hours")] public double Hours { get; set; }
    [JsonPropertyName("efficiency")] public double Efficiency { get; set; }
}

public sealed class CombatState
{
    [JsonPropertyName("playerDamage")] public double PlayerDamage { get; set; } = 1;
    [JsonPropertyName("recoil")] public double Recoil { get; set; } = 1;
    [JsonPropertyName("squadDamage")] public double SquadDamage { get; set; } = 1;
    [JsonPropertyName("enemyDamage")] public double EnemyDamage { get; set; } = 1;
    [JsonPropertyName("fogOfWar")] public bool FogOfWar { get; set; }
}

public sealed class ToggleConfig
{
    [JsonPropertyName("researchMode")] public string ResearchMode { get; set; } = "off";
    [JsonPropertyName("constructMode")] public string ConstructMode { get; set; } = "off";
    [JsonPropertyName("prodMode")] public string ProdMode { get; set; } = "off";
    [JsonPropertyName("maxEfficiency")] public bool MaxEfficiency { get; set; }
    [JsonPropertyName("instantLaws")] public bool InstantLaws { get; set; }
    [JsonPropertyName("minPolitic")] public bool MinPolitic { get; set; }
    [JsonPropertyName("minStability")] public bool MinStability { get; set; }
    [JsonPropertyName("minAuthority")] public bool MinAuthority { get; set; }
    [JsonPropertyName("minCash")] public bool MinCash { get; set; }
    [JsonPropertyName("noFogOfWar")] public bool NoFogOfWar { get; set; }
    [JsonPropertyName("godPlayerDamage")] public bool GodPlayerDamage { get; set; }
    [JsonPropertyName("noRecoil")] public bool NoRecoil { get; set; }
    [JsonPropertyName("boostSquadDamage")] public bool BoostSquadDamage { get; set; }
    [JsonPropertyName("weakEnemies")] public bool WeakEnemies { get; set; }
    [JsonPropertyName("unlockResearchYear")] public bool UnlockResearchYear { get; set; }
    [JsonPropertyName("unlockWarLaws")] public bool UnlockWarLaws { get; set; }
    [JsonPropertyName("fastReplenish")] public bool FastReplenish { get; set; }
}

public sealed class CommandPacket
{
    [JsonPropertyName("id")] public string Id { get; set; } = Guid.NewGuid().ToString("N")[..10];
    [JsonPropertyName("action")] public string Action { get; set; } = "";
    [JsonPropertyName("kind")] public string? Kind { get; set; }
    [JsonPropertyName("stat")] public string? Stat { get; set; }
    [JsonPropertyName("itemId")] public string? ItemId { get; set; }
    [JsonPropertyName("mode")] public string? Mode { get; set; }
    [JsonPropertyName("boost")] public string? Boost { get; set; }
    [JsonPropertyName("cityMap")] public string? CityMap { get; set; }
    [JsonPropertyName("text")] public string? Text { get; set; }
    [JsonPropertyName("index")] public int? Index { get; set; }
    [JsonPropertyName("amount")] public double? Amount { get; set; }
    [JsonPropertyName("preset")] public string? Preset { get; set; }
    [JsonPropertyName("pack")] public string? Pack { get; set; }
    [JsonPropertyName("items")] public List<string>? Items { get; set; }
}

public sealed class ResourceRow
{
    public string Id { get; init; } = "";
    public string Name { get; init; } = "";
    public string Category { get; init; } = "";
    public double Stock { get; init; }
    public string StockText => Math.Round(Stock).ToString("N0");
    public int Rank { get; init; }
}

public sealed class ActiveJobRow
{
    public string Kind { get; init; } = "";
    public string KindBadge { get; init; } = "";
    public string Location { get; init; } = "";
    public string CityMap { get; init; } = "";
    public int Index { get; init; }
    public string Name { get; init; } = "";
    public double Hours { get; init; }
    public string TimeText => $"{Hours:0.#}h ({Hours / 24.0:0.#}d)";
    public string EffText { get; init; } = "";
}

public sealed record ScopeOption(string Label, string CityMap)
{
    public override string ToString() => Label;
}
public sealed record ModeOption(string Label, string Value)
{
    public override string ToString() => Label;
}

public static class ItemCatalog
{
    private static readonly string[] Priority =
    [
        "Resource_Dollars", "Reservists", "Food_Bread", "Food_Canned", "Food_Fish",
        "Resource_Fuel", "Resource_Oil", "Resource_Wheat", "Resource_Meat",
        "Resource_Alcohol", "Resource_Cotton", "Resource_Cloth", "Resource_Wood",
        "Resource_Stone", "Resource_IronOre", "Resource_Iron", "Resource_AluminumOre",
        "Resource_Aluminum", "Resource_CopperOre", "Resource_Copper", "Resource_GoldOre",
        "Resource_Gold", "FirstAidKit_I", "Resource_Coal", "Resource_WoodBoards",
        "Resource_Tabacco", "Tabacco", "AT_Mine"
    ];

    public static int Rank(string id)
    {
        int idx = Array.IndexOf(Priority, id);
        return idx < 0 ? 999 : idx;
    }

    public static string DisplayName(string id) => id switch
    {
        "None" => "Idle",
        "Resource_Dollars" => "Cash ($)",
        "Resource_WoodBoards" => "Wood boards",
        "Tabacco" => "Tobacco",
        "Resource_Tabacco" => "Raw tobacco",
        "Food_Canned" => "Canned meat",
        "FirstAidKit_I" => "First aid kits",
        "AT_Mine" => "Anti-tank mines",
        "Building_Factory_I" => "Military factory",
        "Building_FishFactory" => "Fishery",
        "VAN" => "Van",
        "Indastrial_Law_03" => "Industrial law 03",
        _ => Regex.Replace(
                Regex.Replace(id, @"^(Resource|Building|Food|Weapon)_", "").Replace('_', ' '),
                @"([a-z])([A-Z])", "$1 $2")
    };

    public static string CategoryName(string id) => id switch
    {
        "Resource_Dollars" or "Reservists" => "Money & People",
        "Food_Bread" or "Food_Fish" or "Food_Canned" or "Resource_Wheat" or "Resource_Alcohol" or "Resource_Meat" => "Food & Drink",
        "Resource_Wood" or "Resource_WoodBoards" or "Resource_Cloth" or "Resource_Stone" or "Resource_Cotton" => "Materials",
        "Resource_Oil" or "Resource_Fuel" => "Oil & Fuel",
        "Tabacco" or "Resource_Tabacco" or "Resource_Coal" => "Other Materials",
        "FirstAidKit_I" => "Medical",
        "AT_Mine" => "Mines",
        _ when id.StartsWith("Resource_", StringComparison.OrdinalIgnoreCase) => "Metals & Ore",
        _ when id.StartsWith("Weapon_", StringComparison.OrdinalIgnoreCase) => "Weapons",
        _ when id.StartsWith("Ammo_", StringComparison.OrdinalIgnoreCase) || id.StartsWith("Shell_", StringComparison.OrdinalIgnoreCase) => "Ammunition",
        _ when id.StartsWith("Uniform_", StringComparison.OrdinalIgnoreCase) => "Uniforms",
        _ when id.StartsWith("Scope_", StringComparison.OrdinalIgnoreCase) || id.StartsWith("DTK_", StringComparison.OrdinalIgnoreCase) => "Attachments",
        _ when id.StartsWith("Building_", StringComparison.OrdinalIgnoreCase) => "Buildings",
        _ when Regex.IsMatch(id, @"_(Air|UCAV|Hel)_") => "Aircraft",
        _ when Regex.IsMatch(id, @"LCM-|_(LCAC|Ship)_") => "Ships & Landing",
        _ => "Vehicles"
    };

    public static string FormatHours(double h) => h <= 0 ? "—" : $"{h:0.#}h / {h / 24.0:0.##}d";
}
