part of 'dev_purposes.dart';

/// Security, testing and AI roles — slice of the engine catalogue; order mirrors
/// purposes.go and the picker layout.
const _devPurposesTail = <DevPurpose>[
  // ── Security & labs ──
  DevPurpose(
    id: 'security',
    desc: 'nmap, tshark, tcpdump analysis tooling',
    category: PurposeCategory.security,
  ),
  DevPurpose(
    id: 'network-lab',
    desc: 'capture, scan, throughput tooling + pcap checks',
    category: PurposeCategory.security,
  ),
  DevPurpose(
    id: 'security-monitoring',
    desc: 'defensive — auditd, fail2ban, clamav, lynis',
    category: PurposeCategory.security,
  ),
  DevPurpose(
    id: 'forensics',
    desc: 'sleuthkit, volatility, exiftool, yara + cases dir',
    category: PurposeCategory.security,
  ),
  DevPurpose(
    id: 'malware-lab',
    desc: 'isolated analysis — tools + proven-isolation checks',
    category: PurposeCategory.security,
    minCpus: 2,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'honeypot',
    desc: 'cowrie ssh/telnet honeypot — pip venv install (2G)',
    category: PurposeCategory.security,
    minGiB: 2,
  ),

  DevPurpose(
    id: 'crowdsec',
    desc: 'collaborative ips — crowdsec engine + cscli',
    category: PurposeCategory.security,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'ids',
    desc: 'network ids — suricata + zeek tooling',
    category: PurposeCategory.security,
    minGiB: 4,
  ),
  DevPurpose(
    id: 're-lab',
    desc: 'reverse engineering workbench — ghidra/jadx/cutter (defensive)',
    category: PurposeCategory.security,
    minCpus: 4,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'siem',
    desc: 'xdr/siem — wazuh manager compose',
    category: PurposeCategory.security,
    minCpus: 4,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'vuln-scan',
    desc: 'vulnerability scanning — openvas/gvm greenbone toolkit',
    category: PurposeCategory.security,
    minCpus: 4,
    minGiB: 8,
  ),

  DevPurpose(
    id: 'osint',
    desc: 'osint recon — theharvester + spiderfoot + shodan-cli + amass',
    category: PurposeCategory.security,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'fleet',
    desc: 'endpoint visibility — fleetdm osquery fleet manager + mysql',
    category: PurposeCategory.security,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'velociraptor',
    desc: 'dfir — velociraptor endpoint agent + gui (windows-only server? no — linux ok)',
    category: PurposeCategory.security,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'sast',
    desc: 'sast — semgrep + bandit + gosec + golangci-lint scanners',
    category: PurposeCategory.security,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'secret-scan',
    desc: 'secret scanning — gitleaks + trufflehog binaries',
    category: PurposeCategory.security,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'supply-chain',
    desc: 'supply chain — cosign + syft + trivy + slsa-verifier',
    category: PurposeCategory.security,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'web-fuzz',
    desc: 'web fuzzing — ffuf + nuclei + httpx + katana + feroxbuster',
    category: PurposeCategory.security,
    minGiB: 2,
  ),

  // ── Testing & rescue ──
  DevPurpose(
    id: 'classroom',
    desc: 'student lab — python, jupyter install-if-absent',
    category: PurposeCategory.testing,
  ),
  DevPurpose(
    id: 'package-testing',
    desc: 'installer QA — native PM smoke + clean workspace',
    category: PurposeCategory.testing,
  ),
  DevPurpose(
    id: 'browser-test',
    desc: 'firefox + chromium + headless screenshot smoke',
    category: PurposeCategory.testing,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'rescue',
    desc: 'testdisk, smartctl, ddrescue — recovery toolkit',
    category: PurposeCategory.testing,
  ),
  DevPurpose(
    id: 'k8s-lab',
    desc: 'kind ephemeral kubernetes clusters inside docker (4CPU/8G)',
    category: PurposeCategory.testing,
    minCpus: 4,
    minGiB: 8,
  ),

  DevPurpose(
    id: 'e2e-lab',
    desc: 'ui e2e testing — playwright/selenium grid bits',
    category: PurposeCategory.testing,
    minCpus: 4,
    minGiB: 8,
  ),

  DevPurpose(
    id: 'loadtest',
    desc: 'load testing — k6 + hey + vegeta + iperf3 throughput probes',
    category: PurposeCategory.testing,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'nested-virt',
    desc: 'nested virtualization lab — kvm/libvirt inside the guest (needs host nested=1)',
    category: PurposeCategory.testing,
    minCpus: 4,
    minGiB: 4,
  ),

  // ── AI & data ──
  DevPurpose(
    id: 'local-ai',
    desc: 'ollama install-if-absent + model cache (4CPU/16G)',
    category: PurposeCategory.ai,
    minCpus: 4,
    minGiB: 16,
  ),
  DevPurpose(
    id: 'ai-cli',
    desc: 'gemini/claude CLIs — keys via provision.env (API keys)',
    category: PurposeCategory.ai,
    needsEnv: ['GEMINI_API_KEY', 'ANTHROPIC_API_KEY', 'DEVIN_API_KEY'],
  ),
  DevPurpose(
    id: 'open-webui',
    desc: 'open webui llm front-end — compose + api probe (4G)',
    category: PurposeCategory.ai,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'comfyui',
    desc: 'comfyui node diffusion ui — git + venv, gpu optional (4CPU/8G)',
    category: PurposeCategory.ai,
    minCpus: 4,
    minGiB: 8,
  ),
];
