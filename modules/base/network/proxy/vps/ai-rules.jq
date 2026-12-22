# Input is .lists from v2fly/domain-list-community. Compare rules without
# attributes so a telemetry or region annotation cannot bypass an exclusion.
def rules($name):
  .[$name].rules | select(length > 0) // error("Missing GeoSite list: " + $name)
  | map(split(":@")[0]);

# Keep downloads, shared asset/support sites and domestic tools on their
# existing routes. The subscription's LAN and CN rules still take priority.
def excluded:
  rules("huggingface") + rules("envato") + rules("liveperson") + rules("category-ai-cn")
  + ["domain:ollama.com", "domain:lmstudio.ai", "domain:kimi.ai", "domain:moonshot.ai"];

# Only dedicated endpoints missing from the pinned list. Never include all
# of googleapis.com, clients.google.com or a shared login/storage domain.
def extra:
  [
    "domain:runwayml.com", "domain:suno.com", "domain:suno.ai",
    "full:alkalicore-pa.clients.google.com",
    "full:alkalimakersuite-pa.clients.google.com",
    "full:webchannel-alkalimakersuite-pa.clients.google.com",
    "full:appsgenaiserver-pa.clients.google.com",
    "full:appsgenaiserver-pa.clients6.google.com",
    "full:appsgenaiserver-pa.googleapis.com",
    # Vertex AI global, regional and multi-region endpoints.
    "full:aiplatform.googleapis.com",
    "regexp:^[a-z]+-[a-z]+[0-9]+-aiplatform\\.googleapis\\.com$",
    "full:aiplatform.us.rep.googleapis.com",
    "full:aiplatform.eu.rep.googleapis.com"
  ];

# Classical provider entries have no action. Both protocols use the same list.
def mihomo:
  (index(":") // error("Invalid GeoSite rule")) as $sep
  | ({domain:"DOMAIN-SUFFIX", full:"DOMAIN", regexp:"DOMAIN-REGEX", keyword:"DOMAIN-KEYWORD"}
      [.[:$sep]] // error("Unknown GeoSite rule type")) as $type
  | .[$sep+1:] as $value
  | if $value == "" or ($value | contains(",")) then error("Invalid Mihomo domain rule")
    else $type + "," + $value end;

INDEX(.[]; .name)
| (rules("category-ai-!cn") + extra - excluded)
| unique[] | mihomo
