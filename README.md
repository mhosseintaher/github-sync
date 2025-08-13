# GitHub Repository Sync Script

A powerful bash script that recursively discovers Git repositories and syncs them to GitHub with intelligent naming conventions. Perfect for migrating from GitLab or organizing local repositories.

## 🚀 Features

- **Smart Directory Structure Preservation** - Uses underscores (`_`) for path separation while preserving existing dashes (`-`) and underscores (`_`) in folder names
- **Flexible Base Directory Control** - Specify custom base directories for consistent repository naming
- **Comprehensive Git Status Checking** - Automatically skips repositories with uncommitted/untracked changes
- **Complete Branch Migration** - Pushes ALL branches (local and remote tracking branches)
- **Clean Start Every Time** - Prompts to delete existing log files or auto-deletes with `--yes` flag
- **Detailed Logging** - Specific skip reasons and comprehensive migration logs
- **Dry-Run Mode** - Test your migration before making actual changes
- **Resume-Free Design** - Let Git handle everything naturally without complex state management

## 📋 Prerequisites

- **Dependencies**: `curl`, `jq`, `git`
- **GitHub Personal Access Token** with appropriate scopes
- **SSH access** to GitHub (script uses SSH for Git operations)

### Install Dependencies

**macOS (using Homebrew):**
```bash
brew install curl jq git
```

**Ubuntu/Debian:**
```bash
sudo apt-get install curl jq git
```

## 🔑 GitHub Token Setup

1. Go to [GitHub Settings → Personal Access Tokens](https://github.com/settings/tokens)
2. Create a new **classic token** with these scopes:
   - `repo` (Full control of private repositories)
   - `delete_repo` (Delete repositories - optional)
   - `user` (Read user profile data)
   - `admin:org` (Full control of orgs - if using organization)

3. Copy your token for use with the script

## 📖 Usage

### Basic Syntax

```bash
GITHUB_TOKEN=your_token GITHUB_ORG=your_org ./github-sync.sh [OPTIONS] [SEARCH_DIRECTORY]
```

### Environment Variables

| Variable | Required | Description |
|----------|----------|-------------|
| `GITHUB_TOKEN` | ✅ | Your GitHub personal access token |
| `GITHUB_ORG` | ❌ | Target GitHub organization (defaults to personal account) |

### Command Line Options

| Option | Description |
|--------|-------------|
| `--dry-run` | Show what would be done without making changes |
| `--verbose` | Enable detailed output |
| `--yes` | Automatically answer yes to prompts (non-interactive mode) |
| `--base-dir DIR` | Use DIR as base directory for repository naming |
| `--help` | Show help message |

## 🎯 Repository Naming Convention

Since GitHub doesn't support subgroups like GitLab, directory hierarchy is flattened using underscores:

### Examples

| Directory Structure | Generated Repository Name |
|-------------------|---------------------------|
| `christina/capture411/smarty/ai-cui-detector` | `christina_capture411_smarty_ai-cui-detector` |
| `christina/capture411/homefront/console` | `christina_capture411_homefront_console` |
| `academy/legecy_app` | `academy_legecy_app` |
| `projects/team/backend-api` | `projects_team_backend-api` |

### Formatting Rules

- **Directory separators** (`/`) → **underscores** (`_`)
- **Existing dashes** (`-`) and **underscores** (`_`) in folder names are **preserved**
- **Lowercase conversion** applied
- **Invalid characters** replaced with underscores

## 🔧 Base Directory Handling

### Default Behavior
Uses the search directory as base for naming:

```bash
./github-sync.sh ./academy
# Result: academy_legecy_app, academy_new-project
```

### With --base-dir
Uses specified directory as base for naming:

```bash
./github-sync.sh --base-dir ~/code ./academy
# Scans ./academy but names relative to ~/code
# Result: academy_legecy_app (clean, contextual naming)
```

```bash
./github-sync.sh --base-dir ~/projects ~/projects/team/backend
# Result: team_backend_api, team_backend_services
```

## 📋 Step-by-Step Tutorial

### 1. Basic Repository Sync

Sync repositories from current directory to your personal GitHub account:

```bash
# Dry run first (recommended)
GITHUB_TOKEN=ghp_xxx ./github-sync.sh --dry-run --verbose

# If everything looks good, run for real
GITHUB_TOKEN=ghp_xxx ./github-sync.sh --yes
```

### 2. Sync to Organization

Sync repositories to a specific GitHub organization:

```bash
# Interactive mode
GITHUB_TOKEN=ghp_xxx GITHUB_ORG=myorg ./github-sync.sh

# Non-interactive mode
GITHUB_TOKEN=ghp_xxx GITHUB_ORG=myorg ./github-sync.sh --yes
```

### 3. Sync Specific Directory

Target a specific subdirectory for migration:

```bash
# Sync only academy projects
GITHUB_TOKEN=ghp_xxx GITHUB_ORG=myorg ./github-sync.sh ./academy --yes --verbose

# Results: academy_legecy_app, academy_new-academy, academy_template-academy
```

### 4. Using Custom Base Directory

Get clean repository names using a higher-level base directory:

```bash
# From ~/code directory, scan academy but use code as base
cd ~/code
GITHUB_TOKEN=ghp_xxx GITHUB_ORG=myorg ./github-sync.sh --base-dir ~/code ./academy --yes

# This gives you academy_* names instead of just the folder names
```

### 5. Advanced Scenarios

**Scan deep directories with context:**
```bash
GITHUB_TOKEN=ghp_xxx GITHUB_ORG=myorg ./github-sync.sh \
  --base-dir ~/projects \
  ~/projects/team/backend/services \
  --yes --verbose

# Result: team_backend_services_api, team_backend_services_auth
```

**Migrate from specific path:**
```bash
GITHUB_TOKEN=ghp_xxx GITHUB_ORG=myorg ./github-sync.sh \
  --verbose /path/to/repos
```

## ⚠️ Important Behaviors

### Git Status Checking
The script automatically skips repositories with:
- **Uncommitted changes** (staged or unstaged)
- **Untracked files**
- **Local commits ahead of remote**

Skipped repositories are logged with specific reasons in `github-sync-skipped.txt`.

### Branch Handling
- **All branches** are pushed (local and remote tracking branches)
- **Main/master branch** is pushed first with upstream tracking
- **Failed branch pushes** are logged but don't stop the migration
- **Branch conflicts** are handled gracefully

### Fresh Start Behavior
Each run:
1. **Detects existing log files** from previous runs
2. **Prompts for deletion** (or auto-deletes with `--yes`)
3. **Starts with clean logs** timestamped for the current run
4. **No resume functionality** - Git handles everything naturally

## 📁 Generated Files

| File | Purpose |
|------|---------|
| `github-sync.log` | Complete migration log with timestamps |
| `github-sync-skipped.txt` | Repositories skipped with specific reasons |
| `github-sync-repo-map.json` | Repository mapping (created/deleted each run) |

## 🐛 Troubleshooting

### Common Issues

**Token Authentication Fails:**
```bash
# Test your token
GITHUB_TOKEN=your_token curl -H "Authorization: token $GITHUB_TOKEN" https://api.github.com/user
```

**Repository Already Exists:**
- Script detects existing repositories and updates them
- All branches are pushed, existing content is preserved

**Uncommitted Changes:**
```bash
# Check what's uncommitted
cd problematic-repo
git status
git diff
git add . && git commit -m "Pre-migration commit"
```

**SSH Key Issues:**
```bash
# Test SSH access
ssh -T git@github.com
# Should return: "Hi username! You've successfully authenticated..."
```

**Permission Denied:**
- Ensure your token has correct scopes
- For organizations, verify you have repository creation permissions

### Debug Mode

Run with maximum verbosity:
```bash
GITHUB_TOKEN=your_token GITHUB_ORG=myorg ./github-sync.sh --dry-run --verbose
```

## 🎉 Real-World Examples

### Example 1: Academy Projects
```bash
cd ~/code
GITHUB_TOKEN=ghp_xxx GITHUB_ORG=taherbase ./github-sync.sh \
  --base-dir ~/code ./academy --yes --verbose

# Results:
# ✅ academy_legecy_app
# ✅ academy_new-academy  
# ✅ academy_template-academy
```

### Example 2: Multi-Level Projects
```bash
GITHUB_TOKEN=ghp_xxx GITHUB_ORG=mycompany ./github-sync.sh \
  --base-dir ~/projects \
  ~/projects/team-alpha/backend \
  --yes

# Results:
# ✅ team-alpha_backend_api
# ✅ team-alpha_backend_services
# ✅ team-alpha_backend_utils
```

### Example 3: Clean Migration
```bash
# 1. Dry run to verify naming
GITHUB_TOKEN=ghp_xxx GITHUB_ORG=myorg ./github-sync.sh --dry-run

# 2. Review the output, then run for real
GITHUB_TOKEN=ghp_xxx GITHUB_ORG=myorg ./github-sync.sh --yes

# 3. Check results
cat github-sync.log
cat github-sync-skipped.txt
```

## 🔒 Security Best Practices

1. **Never commit your token** to version control
2. **Use environment files** for token management:
   ```bash
   echo "GITHUB_TOKEN=your_token_here" > .env
   source .env
   ./github-sync.sh --yes
   ```
3. **Rotate tokens regularly**
4. **Use organization tokens** with minimal required scopes
5. **Review the dry-run output** before actual migration

## 🤝 Contributing

1. Fork the repository
2. Create a feature branch
3. Test your changes thoroughly
4. Submit a pull request with clear description

## 📄 License

This script is provided as-is for educational and productivity purposes. Use at your own risk and always test with `--dry-run` first.

---

**Happy syncing!** 🚀 

For issues or feature requests, please check the existing logs and error messages first, then create an issue with relevant details.