part of 'dev_purposes.dart';

/// Development roles — slice of the engine catalogue; order mirrors
/// purposes.go and the picker layout.
const _devPurposesDevelopment = <DevPurpose>[
  // ── Development ──
  DevPurpose(
    id: 'general',
    desc: 'git, fetchers, archive tools, make',
    category: PurposeCategory.development,
  ),
  DevPurpose(
    id: 'python',
    desc: 'python3 + pip + venv smoke',
    category: PurposeCategory.development,
  ),
  DevPurpose(
    id: 'node',
    desc: 'nodejs + npm + install smoke',
    category: PurposeCategory.development,
  ),
  DevPurpose(
    id: 'go',
    desc: 'go toolchain + build smoke',
    category: PurposeCategory.development,
  ),
  DevPurpose(
    id: 'rust',
    desc: 'rustup/cargo — installs when absent',
    category: PurposeCategory.development,
  ),
  DevPurpose(
    id: 'cpp',
    desc: 'gcc/g++/gdb + cmake + ninja compile smoke',
    category: PurposeCategory.development,
  ),
  DevPurpose(
    id: 'flutter',
    desc: 'Flutter stable clone + linux desktop toolchain (4CPU/8G min)',
    category: PurposeCategory.development,
    minCpus: 4,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'dotnet',
    desc: '.NET SDK via dotnet-install script',
    category: PurposeCategory.development,
    minCpus: 2,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'java',
    desc: 'JDK + maven + javac smoke',
    category: PurposeCategory.development,
    minCpus: 2,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'android',
    desc: 'Android SDK cmdline-tools + platform-tools + adb',
    category: PurposeCategory.development,
    minCpus: 4,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'docker',
    desc: 'docker engine + compose + run smoke',
    category: PurposeCategory.development,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'podman',
    desc: 'podman rootless containers',
    category: PurposeCategory.development,
  ),
  DevPurpose(
    id: 'frontend',
    desc: 'node + TypeScript compile + headless browser',
    category: PurposeCategory.development,
    minCpus: 2,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'backend',
    desc: 'API host — port bind + outbound https',
    category: PurposeCategory.development,
  ),
  DevPurpose(
    id: 'ci-runner',
    desc: 'CI runner — git, docker, workspace (4CPU/8G)',
    category: PurposeCategory.development,
    minCpus: 4,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'kubernetes',
    desc: 'kubectl + helm install-if-absent',
    category: PurposeCategory.development,
  ),
  DevPurpose(
    id: 'quickgui',
    desc: 'quickgui/Quickemu dev — flutter + qemu + /dev/kvm (8CPU/16G)',
    category: PurposeCategory.development,
    minCpus: 8,
    minGiB: 16,
  ),
  DevPurpose(
    id: 'php',
    desc: 'php-cli + php-fpm + composer + common extensions (2G)',
    category: PurposeCategory.development,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'ruby',
    desc: 'ruby + bundler + native build deps (2G)',
    category: PurposeCategory.development,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'data-science',
    desc: 'jupyterlab + pandas + scikit-learn + polars (2CPU/8G)',
    category: PurposeCategory.development,
    minCpus: 2,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'embedded-dev',
    desc: 'arm-none-eabi-gcc + openocd + esptool + platformio (4G)',
    category: PurposeCategory.development,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'gamedev',
    desc: 'godot editor + headless export templates (4G)',
    category: PurposeCategory.development,
    minGiB: 4,
  ),

  DevPurpose(
    id: 'ci-controller',
    desc: 'ci controller — jenkins pkg or woodpecker compose',
    category: PurposeCategory.development,
    minCpus: 4,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'code-server',
    desc: 'vscode in the browser — coder code-server',
    category: PurposeCategory.development,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'elixir',
    desc: 'elixir/erlang dev — otp + elixir + mix smoke',
    category: PurposeCategory.development,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'fpga-dev',
    desc: 'foss fpga toolchain — yosys/nextpnr/icestorm/verilator',
    category: PurposeCategory.development,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'kernel-dev',
    desc: 'linux kernel hacking — build deps + virtme/qemu test loop',
    category: PurposeCategory.development,
    minCpus: 4,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'latex',
    desc: 'document authoring — texlive + pandoc + build smoke',
    category: PurposeCategory.development,
    minGiB: 4,
  ),

  DevPurpose(
    id: 'iac',
    desc: 'infrastructure-as-code — terraform/opentofu/terragrunt/pulumi/crossplane CLIs',
    category: PurposeCategory.development,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'ansible',
    desc: 'config management — ansible-core + ansible-lint + adhoc ping smoke',
    category: PurposeCategory.development,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'bun-deno',
    desc: 'modern js runtimes — bun + deno install-if-absent',
    category: PurposeCategory.development,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'kotlin',
    desc: 'kotlin dev — sdkman + kotlin compiler + kotlinc smoke',
    category: PurposeCategory.development,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'scala',
    desc: 'scala dev — scala-cli + coursier install-if-absent',
    category: PurposeCategory.development,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'r-lang',
    desc: 'r stats — r-base + curated cran debs + renv smoke',
    category: PurposeCategory.development,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'julia',
    desc: 'julia scientific computing — juliaup + release channel',
    category: PurposeCategory.development,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'lua',
    desc: 'lua scripting — interpreter + luarocks + busted',
    category: PurposeCategory.development,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'perl',
    desc: 'perl scripting — core + cpanminus + common libs',
    category: PurposeCategory.development,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'gitops',
    desc: 'gitops — flux + argocd + kustomize CLIs for k8s GitOps',
    category: PurposeCategory.development,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'data-eng',
    desc: 'data engineering — dbt-core + duckdb + sqlfluff in a venv',
    category: PurposeCategory.development,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'static-site',
    desc: 'static site gen — hugo + mkdocs-material',
    category: PurposeCategory.development,
    minGiB: 1,
  ),

  DevPurpose(
    id: 'coder',
    desc: 'dev environments — coder remote dev workspace server',
    category: PurposeCategory.development,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'windows-toolkit',
    desc: 'windows dev workstation — winget git/vscode/ffmpeg/python/node',
    category: PurposeCategory.development,
  ),
];
