import type { ExtensionAPI } from "@oh-my-pi/pi-coding-agent";
import { homedir } from "node:os";
import { join } from "node:path";
import { readFileSync } from "node:fs";

// Adapted from github.com/h2ik/omp-bedrock-profiles (MIT). Reads
// ~/.omp/bedrock.yml, which stays untracked because the ARNs hold the account ID.
const CONFIG_PATH = join(homedir(), ".omp", "bedrock.yml");
const DEFAULT_PROVIDER = "bedrock-profiles";

interface ProfileModel {
  id: string;
  name?: string;
  contextWindow?: number;
  maxTokens?: number;
  reasoning?: boolean;
  input?: string[];
  thinking?: string[];
  cost?: { input: number; output: number; cacheRead: number; cacheWrite: number };
}

interface BedrockProfilesConfig {
  provider?: string;
  baseUrl?: string;
  awsProfile?: string;
  models?: ProfileModel[];
}

function readConfig(): BedrockProfilesConfig | undefined {
  let parsed: unknown;
  try {
    parsed = Bun.YAML.parse(readFileSync(CONFIG_PATH, "utf8"));
  } catch {
    return undefined;
  }
  const block = (parsed as Record<string, unknown> | null)?.bedrockProfiles as
    | BedrockProfilesConfig
    | undefined;
  if (!block || !Array.isArray(block.models) || block.models.length === 0) {
    return undefined;
  }
  return block;
}

export default function bedrockProfiles(pi: ExtensionAPI): void {
  const config = readConfig();
  if (!config) return;

  if (config.awsProfile && !process.env.AWS_PROFILE) {
    process.env.AWS_PROFILE = config.awsProfile;
  }

  pi.registerProvider(config.provider ?? DEFAULT_PROVIDER, {
    baseUrl: config.baseUrl ?? "https://bedrock-runtime.us-east-1.amazonaws.com",
    api: "bedrock-converse-stream",
    apiKey: "<authenticated>",
    models: config.models!.map((m) => ({
      id: m.id,
      name: m.name ?? m.id,
      api: "bedrock-converse-stream",
      reasoning: m.reasoning ?? false,
      input: m.input ?? ["text"],
      thinking: m.thinking,
      contextWindow: m.contextWindow,
      maxTokens: m.maxTokens,
      cost: m.cost,
    })),
  });
}
