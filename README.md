# GitHub Repository Sync Script

Automated script to sync git repositories to GitHub (with naming conventions). Perfect for migrating multiple repositories while preserving directory structure and Git history.

## 🚀 Features

### GitHub Sync (`github-sync/`)
- ✅ **Organization Support**: Creates repositories in GitHub organizations
- ✅ **Smart Naming**: Converts directory structure to repository names
- ✅ **SSH Authentication**: Uses SSH for secure Git operations
- ✅ **Branch Preservation**: Migrates all branches (main/master first, then others)
- ✅ **Idempotent**: Resume interrupted migrations safely
- ✅ **Rate Limiting**: Built-in delays to respect GitHub API limits
- ✅ **Progress Tracking**: Complete state management and resume functionality

## 📁 Project Structure

```
github-sync/
├── github-sync.sh           # GitHub migration script (with idempotency)
├── test-github-token.sh     # GitHub token tester
├── .gitignore              # Ignore generated files
├── README.md               # This file
├── github-sync.log          # Execution logs (generated)
├── github-sync-skipped.txt  # Failed repositories (generated)
├── github-sync-completed.txt # Completed repositories (generated)
├── github-sync-state.json   # Current progress state (generated)
└── github-sync-repo-map.json # Repository mapping (generated)
```

## 🔧 Prerequisites

### Required Tools
- `bash` (macOS/Linux)
- `curl` (API calls)
- `jq` (JSON processing)
- `git` (Repository operations)

### Install Dependencies

**macOS (Homebrew):**
```bash
brew install curl jq git
```

**Ubuntu/Debian:**
```bash
sudo apt-get install curl jq git
```

## 🎯 GitHub Setup

### 1. Get GitHub Token
1. Visit: https://github.com/settings/tokens
2. Create "Classic" token with scopes:
   - ✅ `repo` - Full control of private repositories
   - ✅ `user` - Read user profile data
   - ✅ `delete_repo` - Delete repositories (optional)
   - ✅ `admin:org` - Full control of organizations (if using org)
3. Copy the token (starts with `ghp_`)

### 2. Test Token
```bash
# Personal account
GITHUB_TOKEN='ghp_xxxxxxxxxxxx' ./github-sync/test-github-token.sh

# Organization access
GITHUB_TOKEN='ghp_xxxxxxxxxxxx' GITHUB_ORG='your-org' ./github-sync/test-github-token.sh
```

### 3. Run GitHub Sync

**Dry Run (Preview):**
```bash
GITHUB_TOKEN='ghp_xxx' GITHUB_ORG='your-org' ./github-sync/github-sync.sh --dry-run
```

**Real Migration:**
```bash
GITHUB_TOKEN='ghp_xxx' GITHUB_ORG='your-org' ./github-sync/github-sync.sh
```

**Resume Interrupted Migration:**
```bash
GITHUB_TOKEN='ghp_xxx' GITHUB_ORG='your-org' ./github-sync/github-sync.sh --resume
```

**Specific Directory:**
```bash
GITHUB_TOKEN='ghp_xxx' GITHUB_ORG='your-org' ./github-sync/github-sync.sh /path/to/repos
```

### GitHub Naming Convention Example
```
Directory: christina/capture411/homefront/console
Creates:   christina-capture411-homefront-console (repository)
```

## 🔄 GitHub Idempotency Features

The GitHub script includes robust resume functionality:

### Resume Interrupted Migration
If the script stops (network issues, interruption, etc.):
```bash
./github-sync/github-sync.sh --resume
```

### Check Progress
```bash
# Count completed repositories
wc -l github-sync/github-sync-completed.txt

# View current state
cat github-sync/github-sync-state.json

# Monitor real-time logs
tail -f github-sync/github-sync.log
```

### Start Fresh
```bash
# Remove state files to restart
rm github-sync/github-sync-completed.txt github-sync/github-sync-state.json
```

## 📊 Command Reference

### GitLab Commands
```bash
# Test connection
GITLAB_TOKEN='token' ./gitlab-sync/test-gitlab-token.sh

# Dry run
GITLAB_TOKEN='token' GITLAB_USERNAME='user' ./gitlab-sync/gitlab-sync.sh --dry-run

# Real migration
GITLAB_TOKEN='token' GITLAB_USERNAME='user' ./gitlab-sync/gitlab-sync.sh

# Verbose output
GITLAB_TOKEN='token' GITLAB_USERNAME='user' ./gitlab-sync/gitlab-sync.sh --verbose

# Help
./gitlab-sync/gitlab-sync.sh --help
```

### GitHub Commands
```bash
# Test connection
GITHUB_TOKEN='token' ./github-sync/test-github-token.sh

# Test with organization
GITHUB_TOKEN='token' GITHUB_ORG='org' ./github-sync/test-github-token.sh

# Dry run
GITHUB_TOKEN='token' GITHUB_ORG='org' ./github-sync/github-sync.sh --dry-run

# Real migration
GITHUB_TOKEN='token' GITHUB_ORG='org' ./github-sync/github-sync.sh

# Resume migration
GITHUB_TOKEN='token' GITHUB_ORG='org' ./github-sync/github-sync.sh --resume

# Verbose output
GITHUB_TOKEN='token' GITHUB_ORG='org' ./github-sync/github-sync.sh --verbose

# Help
./github-sync/github-sync.sh --help
```

## ⚙️ Configuration

### Environment Variables

**GitLab:**
- `GITLAB_TOKEN` - Personal access token (required)
- `GITLAB_URL` - GitLab instance URL (default: https://gitlab.com)
- `GITLAB_USERNAME` - Your GitLab username (required)

**GitHub:**
- `GITHUB_TOKEN` - Personal access token (required)
- `GITHUB_ORG` - Target organization (optional, defaults to personal account)

### Script Options

**Common:**
- `--dry-run` - Preview without making changes
- `--verbose` - Enable detailed output
- `--help` - Show help message

**GitHub Only:**
- `--resume` - Continue from previous incomplete run

## 🚨 Troubleshooting

### GitLab Issues

**403 Forbidden on Group Creation:**
- ✅ Use self-hosted GitLab with admin permissions
- ❌ GitLab.com restricts group creation via API

**SSH Authentication Failed:**
- Add SSH key to GitLab: Settings → SSH Keys
- Test: `ssh -T git@your-gitlab.com`

### GitHub Issues

**Rate Limiting:**
- Script includes 1-second delays
- For large migrations, GitHub may temporarily rate limit
- Use `--resume` to continue after rate limit expires

**SSH Authentication Failed:**
- Add SSH key to GitHub: Settings → SSH and GPG keys
- Test: `ssh -T git@github.com`

**Repository Already Exists:**
- Script detects existing repositories and skips creation
- Will still attempt to push branches

## 📈 Performance

### Expected Migration Times

**Small repositories (< 10MB):**
- GitLab: ~5-10 seconds per repo
- GitHub: ~3-5 seconds per repo (with rate limiting)

**Large repositories (> 100MB):**
- Depends on upload speed and branch count
- Factor in 1-5 minutes per large repository

### Optimization Tips

1. **Run from fast internet connection**
2. **Use SSD storage for large repositories**
3. **Monitor GitHub API rate limits**
4. **Use `--resume` for large batches**

## 🔒 Security

### Token Security
- Never commit tokens to Git repositories
- Use environment variables for tokens
- Set appropriate token expiration dates
- Revoke tokens when no longer needed

### Repository Privacy
- All repositories are created as **private** by default
- SSH is used for Git operations (more secure than HTTPS)
- Tokens require specific scopes only

## 🧪 Testing

### Small Test Run
```bash
# Create a test directory with a few repos
mkdir test-repos
cd test-repos
git init repo1 && git init repo2

# Test migration
GITHUB_TOKEN='token' GITHUB_ORG='org' ../github-sync/github-sync.sh --dry-run .
```

### Validate Results
1. Check GitHub/GitLab organization for created repositories
2. Clone a repository and verify all branches exist
3. Check Git history is preserved

## 📝 Examples

### Real-World Migration Examples

**Migrate all code from ~/code to GitHub organization:**
```bash
GITHUB_TOKEN='ghp_xxxxxxxxxxxx' GITHUB_ORG='taherbase' ./github-sync/github-sync.sh ~/code
```

**Migrate specific project to GitLab:**
```bash
GITLAB_TOKEN='glpat-xxxxxxxxxxxx' GITLAB_USERNAME='johndoe' GITLAB_URL='https://gitlab.mycompany.com' ./gitlab-sync/gitlab-sync.sh ~/projects/important-project
```

**Resume large migration:**
```bash
GITHUB_TOKEN='ghp_xxxxxxxxxxxx' GITHUB_ORG='mycompany' ./github-sync/github-sync.sh --resume ~/all-projects
```

## 🤝 Contributing

1. Fork the repository
2. Create a feature branch
3. Test your changes
4. Submit a pull request

## 📄 License

MIT License - feel free to use and modify for your needs.

## 🆘 Support

- Check the troubleshooting section above
- Review logs in `*-sync.log` files
- Test tokens with `test-*-token.sh` scripts
- Use `--dry-run` to preview changes

---

**Made with ❤️ for developers who need to migrate repositories efficiently.**
