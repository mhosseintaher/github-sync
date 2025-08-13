#!/bin/bash

# GitHub Repository Sync Script
# Recursively finds git repositories and syncs them to GitHub with proper naming conventions
# Since GitHub doesn't have subgroups, we use naming conventions to maintain hierarchy
# 
# Usage: ./github-sync.sh [--dry-run] [--help]
#
# Environment Variables Required:
# - GITHUB_TOKEN: Your GitHub personal access token
# - GITHUB_ORG: Target GitHub organization name (optional, defaults to personal account)

set -euo pipefail

# Script configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKIP_FILE="${SCRIPT_DIR}/github-sync-skipped.txt"
LOG_FILE="${SCRIPT_DIR}/github-sync.log"
REPO_MAP_FILE="${SCRIPT_DIR}/github-sync-repo-map.json"
COMPLETED_FILE="${SCRIPT_DIR}/github-sync-completed.txt"
STATE_FILE="${SCRIPT_DIR}/github-sync-state.json"

# GitHub configuration
GITHUB_API_URL="https://api.github.com"
GITHUB_TOKEN="${GITHUB_TOKEN:-}"
GITHUB_ORG="${GITHUB_ORG:-}"
GITHUB_USERNAME="${GITHUB_USERNAME:-}"

# Script flags
DRY_RUN=false
VERBOSE=false
RESUME=false
YES=false

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Helper functions
log() {
    echo -e "${1}" | tee -a "${LOG_FILE}"
}

log_info() {
    log "${BLUE}[INFO]${NC} ${1}"
}

log_success() {
    log "${GREEN}[SUCCESS]${NC} ${1}"
}

log_warning() {
    log "${YELLOW}[WARNING]${NC} ${1}"
}

log_error() {
    log "${RED}[ERROR]${NC} ${1}"
}

log_skip() {
    echo "${1}" >> "${SKIP_FILE}"
    log_warning "SKIPPED: ${1}"
}

log_completed() {
    echo "${1}" >> "${COMPLETED_FILE}"
    log_success "COMPLETED: ${1}"
}

# Check if repository was already processed
is_repo_completed() {
    local repo_path="$1"
    [[ -f "$COMPLETED_FILE" ]] && grep -Fxq "$repo_path" "$COMPLETED_FILE"
}

# Save current state
save_state() {
    local current_index="$1"
    local total_repos="$2"
    local search_dir="$3"
    
    jq -n \
        --arg current_index "$current_index" \
        --arg total_repos "$total_repos" \
        --arg search_dir "$search_dir" \
        --arg timestamp "$(date -Iseconds)" \
        '{
            current_index: ($current_index | tonumber),
            total_repos: ($total_repos | tonumber),
            search_dir: $search_dir,
            timestamp: $timestamp
        }' > "$STATE_FILE"
}

# Load previous state
load_state() {
    if [[ -f "$STATE_FILE" ]]; then
        cat "$STATE_FILE"
    else
        echo "{}"
    fi
}

# Check dependencies
check_dependencies() {
    local deps=("curl" "jq" "git")
    local missing=()
    
    for dep in "${deps[@]}"; do
        if ! command -v "$dep" &> /dev/null; then
            missing+=("$dep")
        fi
    done
    
    if [[ ${#missing[@]} -gt 0 ]]; then
        log_error "Missing dependencies: ${missing[*]}"
        log_error "Please install: sudo apt-get install curl jq git (Ubuntu/Debian) or brew install curl jq git (macOS)"
        exit 1
    fi
    
    log_success "All dependencies found"
}

# Validate configuration
validate_config() {
    if [[ -z "$GITHUB_TOKEN" ]]; then
        log_error "GITHUB_TOKEN environment variable is required"
        log_error "Get your token from: https://github.com/settings/tokens"
        log_error "Required scopes: repo, delete_repo, user, admin:org (if using organization)"
        exit 1
    fi
    
    log_success "Configuration validated"
}

# GitHub API helper function
github_api() {
    local method="$1"
    local endpoint="$2"
    local data="${3:-}"
    
    local curl_args=(
        -s
        -X "$method"
        -H "Authorization: token $GITHUB_TOKEN"
        -H "Accept: application/vnd.github.v3+json"
        -H "Content-Type: application/json"
    )
    
    if [[ -n "$data" ]]; then
        curl_args+=(-d "$data")
    fi
    
    local response
    response=$(curl "${curl_args[@]}" "${GITHUB_API_URL}${endpoint}")
    local exit_code=$?
    
    if [[ $exit_code -ne 0 ]]; then
        log_error "API call failed: $method $endpoint"
        return 1
    fi
    
    echo "$response"
}

# Test GitHub API connection
test_github_connection() {
    log_info "Testing GitHub API connection..."
    
    local user_info
    user_info=$(github_api "GET" "/user")
    
    if [[ $? -eq 0 ]] && echo "$user_info" | jq -e '.login' &>/dev/null; then
        local username
        username=$(echo "$user_info" | jq -r '.login')
        GITHUB_USERNAME="$username"
        log_success "Connected to GitHub as: $username"
        
        # Test organization access if specified
        if [[ -n "$GITHUB_ORG" ]]; then
            local org_info
            org_info=$(github_api "GET" "/orgs/$GITHUB_ORG")
            
            if echo "$org_info" | jq -e '.login' &>/dev/null; then
                log_success "Organization access confirmed: $GITHUB_ORG"
            else
                log_error "Cannot access organization: $GITHUB_ORG"
                log_error "Make sure you have access and proper permissions"
                return 1
            fi
        fi
        
        return 0
    else
        log_error "Failed to connect to GitHub API"
        log_error "Response: $user_info"
        return 1
    fi
}

# Find all git repositories recursively
find_git_repositories() {
    local search_dir="${1:-.}"
    local quiet="${2:-false}"
    
    if [[ "$quiet" != "true" ]]; then
        log_info "Discovering git repositories..."
    fi
    
    local repos=()
    
    # Find all .git directories, then get their parent directories
    while IFS= read -r -d '' git_dir; do
        local repo_dir
        repo_dir=$(dirname "$git_dir")
        
        # Skip if it's a bare repository or .git file (submodule)
        if [[ -f "$git_dir" ]]; then
            if [[ "$quiet" != "true" ]]; then
                log_warning "Skipping git submodule: $repo_dir"
            fi
            continue
        fi
        
        # Get absolute path
        repo_dir=$(cd "$repo_dir" && pwd)
        repos+=("$repo_dir")
        
    done < <(find "$search_dir" -name ".git" -type d -print0 2>/dev/null)
    
    if [[ "$quiet" != "true" ]]; then
        log_success "Found ${#repos[@]} git repositories"
        
        # Print repositories for review
        if [[ $VERBOSE == true ]]; then
            for repo in "${repos[@]}"; do
                log_info "  Repository: $repo"
            done
        fi
    fi
    
    # Only output the repo paths
    for repo in "${repos[@]}"; do
        echo "$repo"
    done
}

# Generate GitHub repository name from directory structure
generate_github_repo_name() {
    local repo_path="$1"
    local base_path="$2"
    
    # Get relative path from base directory
    local rel_path
    if command -v realpath &>/dev/null && realpath --help 2>&1 | grep -q -- "--relative-to"; then
        # GNU realpath (Linux)
        rel_path=$(realpath --relative-to="$base_path" "$repo_path")
    else
        # macOS fallback
        local abs_base abs_repo
        abs_base=$(cd "$base_path" 2>/dev/null && pwd || echo "$base_path")
        abs_repo=$(cd "$repo_path" 2>/dev/null && pwd || echo "$repo_path")
        rel_path="${abs_repo#$abs_base/}"
        # If paths are the same, it means repo is in base directory
        if [[ "$rel_path" == "$abs_repo" ]]; then
            rel_path=$(basename "$repo_path")
        fi
    fi
    
    # Convert path to GitHub-friendly repository name
    # Replace directory separators with hyphens and clean up
    local repo_name
    repo_name=$(echo "$rel_path" | tr '/' '-' | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9\-]/-/g' | sed 's/--*/-/g' | sed 's/^-//; s/-$//')
    
    # Ensure it's a valid GitHub repo name (no leading/trailing hyphens, max length)
    repo_name=$(echo "$repo_name" | sed 's/^-*//; s/-*$//')
    
    # Truncate if too long (GitHub limit is 100 chars)
    if [[ ${#repo_name} -gt 100 ]]; then
        repo_name="${repo_name:0:97}..."
    fi
    
    echo "$repo_name"
}

# Create repository mapping
create_repository_map() {
    log_info "Creating repository mapping..."
    
    local base_dir="${1:-.}"
    # Redirect stderr to null to avoid log pollution in the output capture
    local repos=()
    while IFS= read -r repo; do
        if [[ -n "$repo" && "$repo" =~ ^/ ]]; then  # Only capture actual file paths
            repos+=("$repo")
        fi
    done < <(find_git_repositories "$base_dir" 2>/dev/null)
    
    local repo_map="[]"
    
    for repo_path in "${repos[@]}"; do
        local github_repo_name
        github_repo_name=$(generate_github_repo_name "$repo_path" "$base_dir")
        
        # Get current branches
        local branches=()
        if pushd "$repo_path" &>/dev/null; then
            while IFS= read -r branch; do
                if [[ -n "$branch" ]]; then
                    branches+=("$branch")
                fi
            done < <(git branch -a | grep -v HEAD | sed 's/^\* //; s/^  //; s/remotes\/origin\///g' | sort -u)
            popd &>/dev/null
        fi
        
        local branch_json="[]"
        if [[ ${#branches[@]} -gt 0 ]]; then
            branch_json=$(printf '%s\n' "${branches[@]}" | jq -R . | jq -s .)
        fi
        
        # Get relative path for logging
        local rel_path_display
        rel_path_display=$(echo "$repo_path" | sed "s|^$base_dir/||")
        
        local repo_entry
        repo_entry=$(jq -n \
            --arg local_path "$repo_path" \
            --arg github_repo_name "$github_repo_name" \
            --arg original_path "$rel_path_display" \
            --argjson branches "$branch_json" \
            '{
                local_path: $local_path,
                github_repo_name: $github_repo_name,
                original_path: $original_path,
                branches: $branches,
                status: "pending"
            }')
        
        repo_map=$(echo "$repo_map" | jq ". + [$repo_entry]")
    done
    
    echo "$repo_map" | jq . > "$REPO_MAP_FILE"
    log_success "Repository map created: $REPO_MAP_FILE"
    
    # Display mapping summary
    local count
    count=$(echo "$repo_map" | jq length)
    log_info "Mapped $count repositories:"
    
    if [[ $VERBOSE == true ]]; then
        echo "$repo_map" | jq -r '.[] | "  \(.local_path) -> \(.github_repo_name)"'
    fi
}

# Create GitHub repository
create_github_repository() {
    local repo_name="$1"
    
    log_info "Creating GitHub repository: $repo_name" >&2
    
    # Check if repository exists
    local owner
    if [[ -n "$GITHUB_ORG" ]]; then
        owner="$GITHUB_ORG"
    else
        owner="$GITHUB_USERNAME"
    fi
    
    local existing_repo
    existing_repo=$(github_api "GET" "/repos/$owner/$repo_name" 2>/dev/null)
    
    if echo "$existing_repo" | jq -e '.name' &>/dev/null; then
        log_info "Repository exists: $repo_name" >&2
        local ssh_url
        ssh_url=$(echo "$existing_repo" | jq -r '.ssh_url')
        echo "$ssh_url"
        return 0
    fi
    
    # Create repository
    local create_data
    create_data=$(jq -n \
        --arg name "$repo_name" \
        --arg description "Migrated from local repository" \
        '{
            name: $name,
            description: $description,
            private: true,
            has_issues: true,
            has_projects: false,
            has_wiki: false,
            auto_init: false
        }')
    
    # Add organization if specified
    local endpoint="/user/repos"
    if [[ -n "$GITHUB_ORG" ]]; then
        endpoint="/orgs/$GITHUB_ORG/repos"
    fi
    
    if [[ $DRY_RUN == true ]]; then
        log_info "[DRY RUN] Would create repository: $repo_name" >&2
        echo "git@github.com:$owner/$repo_name.git"
        return 0
    fi
    
    local created_repo
    created_repo=$(github_api "POST" "$endpoint" "$create_data")
    
    if echo "$created_repo" | jq -e '.name' &>/dev/null; then
        local ssh_url
        ssh_url=$(echo "$created_repo" | jq -r '.ssh_url')
        log_success "Created repository: $repo_name" >&2
        log_info "SSH URL: $ssh_url" >&2
        echo "$ssh_url"
        return 0
    else
        log_error "Failed to create repository: $repo_name" >&2
        log_error "Response: $created_repo" >&2
        return 1
    fi
}

# Migrate repository to GitHub
migrate_repository() {
    local repo_entry="$1"
    
    local local_path
    local_path=$(echo "$repo_entry" | jq -r '.local_path')
    
    local github_repo_name
    github_repo_name=$(echo "$repo_entry" | jq -r '.github_repo_name')
    
    local branches
    branches=$(echo "$repo_entry" | jq -r '.branches[]')
    
    log_info "Migrating repository: $local_path -> $github_repo_name"
    
    # Create repository (capture output properly)
    local ssh_url
    ssh_url=$(create_github_repository "$github_repo_name" 2>/dev/null)
    
    if [[ $? -ne 0 ]]; then
        log_skip "Repository: $local_path (failed to create GitHub repository)"
        return 1
    fi
    
    if [[ $DRY_RUN == true ]]; then
        log_info "[DRY RUN] Would migrate repository to: $ssh_url"
        return 0
    fi
    
    # Navigate to repository
    if ! pushd "$local_path" &>/dev/null; then
        log_skip "Repository: $local_path (cannot access directory)"
        return 1
    fi
    
    # Remove existing origin remote
    if git remote get-url origin &>/dev/null; then
        log_info "Removing existing origin remote"
        git remote remove origin
    fi
    
    # Add GitHub remote
    log_info "Adding GitHub remote: $ssh_url"
    git remote add origin "$ssh_url"
    
    # Push all branches
    local main_branch=""
    local pushed_branches=()
    
    # Determine main branch (main, master, or first branch)
    for branch in $branches; do
        if [[ "$branch" == "main" || "$branch" == "master" ]]; then
            main_branch="$branch"
            break
        fi
    done
    
    if [[ -z "$main_branch" ]]; then
        main_branch=$(echo "$branches" | head -n1)
    fi
    
    # Push main branch first
    if [[ -n "$main_branch" ]]; then
        log_info "Pushing main branch: $main_branch"
        if git push -u origin "$main_branch"; then
            pushed_branches+=("$main_branch")
            log_success "Pushed branch: $main_branch"
        else
            log_warning "Failed to push branch: $main_branch"
        fi
    fi
    
    # Push other branches
    for branch in $branches; do
        if [[ "$branch" != "$main_branch" ]]; then
            log_info "Pushing branch: $branch"
            if git push origin "$branch"; then
                pushed_branches+=("$branch")
                log_success "Pushed branch: $branch"
            else
                log_warning "Failed to push branch: $branch"
            fi
        fi
    done
    
    popd &>/dev/null
    
    log_success "Migration completed for: $local_path"
    if [[ ${#pushed_branches[@]} -gt 0 ]]; then
        log_info "Pushed branches: ${pushed_branches[*]}"
    else
        log_warning "No branches were successfully pushed"
    fi
    
    # Mark as completed
    log_completed "$local_path"
    
    return 0
}

# Process all repositories
process_repositories() {
    log_info "Processing repositories from map file..."
    
    if [[ ! -f "$REPO_MAP_FILE" ]]; then
        log_error "Repository map file not found: $REPO_MAP_FILE"
        return 1
    fi
    
    local repo_map
    repo_map=$(cat "$REPO_MAP_FILE")
    
    local total_repos
    total_repos=$(echo "$repo_map" | jq length)
    
    # Check for resume
    local start_index=0
    local state
    state=$(load_state)
    
    if [[ "$RESUME" == true ]] && [[ -f "$COMPLETED_FILE" ]]; then
        local completed_count
        completed_count=$(wc -l < "$COMPLETED_FILE" 2>/dev/null || echo "0")
        start_index=$completed_count
        log_info "Resuming from repository $((start_index + 1))/$total_repos"
        log_info "Already completed: $completed_count repositories"
    elif [[ -f "$COMPLETED_FILE" ]]; then
        local completed_count
        completed_count=$(wc -l < "$COMPLETED_FILE" 2>/dev/null || echo "0")
        if [[ $completed_count -gt 0 ]] && [[ "$DRY_RUN" == false ]]; then
            log_warning "Found $completed_count completed repositories from previous run"
            log_warning "Use --resume to continue from where you left off, or delete $COMPLETED_FILE to start fresh"
            read -p "Continue anyway and potentially re-process completed repos? (y/N): " -n 1 -r
            echo
            if [[ ! $REPLY =~ ^[Yy]$ ]]; then
                log_info "Migration cancelled. Use --resume flag to continue from previous state."
                return 0
            fi
        fi
    fi
    
    log_info "Processing $total_repos repositories (starting from $((start_index + 1)))..."
    
    local success_count=0
    local skip_count=0
    local already_completed_count=0
    
    for i in $(seq $start_index $((total_repos - 1))); do
        local repo_entry
        repo_entry=$(echo "$repo_map" | jq ".[$i]")
        
        local local_path
        local_path=$(echo "$repo_entry" | jq -r '.local_path')
        
        # Check if already completed
        if is_repo_completed "$local_path"; then
            log_info "Repository $((i + 1))/$total_repos: $local_path [ALREADY COMPLETED]"
            ((already_completed_count++))
            continue
        fi
        
        log_info "Processing repository $((i + 1))/$total_repos: $local_path"
        
        # Save current progress
        save_state "$i" "$total_repos" "$(dirname "$REPO_MAP_FILE")"
        
        if migrate_repository "$repo_entry"; then
            ((success_count++))
        else
            ((skip_count++))
        fi
        
        echo # Empty line for readability
        
        # Add small delay to avoid hitting GitHub rate limits
        if [[ "$DRY_RUN" == false ]]; then
            sleep 1
        fi
    done
    
    log_success "Migration completed!"
    log_info "Successfully migrated: $success_count repositories"
    if [[ $already_completed_count -gt 0 ]]; then
        log_info "Already completed: $already_completed_count repositories"
    fi
    if [[ $skip_count -gt 0 ]]; then
        log_warning "Skipped: $skip_count repositories (see $SKIP_FILE)"
    fi
    
    # Clean up state file on successful completion
    if [[ $skip_count -eq 0 ]] && [[ "$DRY_RUN" == false ]]; then
        rm -f "$STATE_FILE"
        log_info "All repositories processed successfully. State file cleaned up."
    fi
}

# Main execution function
main() {
    local search_dir="${1:-.}"
    
    # Initialize log files (but preserve completed file for resume functionality)
    if [[ "$RESUME" != true ]]; then
        : > "$LOG_FILE"
        : > "$SKIP_FILE"
        # Don't clear completed file - let the process_repositories function handle it
    else
        # Append to existing log when resuming
        echo "=== RESUMING MIGRATION ===" >> "$LOG_FILE"
    fi
    
    log_info "GitHub Repository Sync Script Starting..."
    log_info "Search directory: $search_dir"
    log_info "GitHub API: $GITHUB_API_URL"
    if [[ -n "$GITHUB_ORG" ]]; then
        log_info "Target Organization: $GITHUB_ORG"
    else
        log_info "Target: Personal account"
    fi
    
    check_dependencies
    validate_config
    test_github_connection
    
    create_repository_map "$search_dir"
    
    if [[ $DRY_RUN == false ]] && [[ $YES == false ]]; then
        read -p "Proceed with migration? (y/N): " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            log_info "Migration cancelled by user"
            return 0
        fi
    elif [[ $YES == true ]] && [[ $DRY_RUN == false ]]; then
        log_info "Auto-confirming migration (--yes flag used)"
    fi
    
    process_repositories
    
    log_success "GitHub sync completed!"
    log_info "Log file: $LOG_FILE"
    log_info "Skipped repositories: $SKIP_FILE"
    log_info "Repository map: $REPO_MAP_FILE"
}

# Show help
show_help() {
    cat << EOF
GitHub Repository Sync Script

DESCRIPTION:
    Recursively discovers git repositories and syncs them to GitHub with proper 
    naming conventions since GitHub doesn't have subgroups like GitLab.
    
    Directory structure is preserved using repository naming:
    - christina/capture411/homefront/console -> christina-capture411-homefront-console
    - All repositories are created as private by default
    - SSH is used for Git operations

USAGE:
    $0 [OPTIONS] [SEARCH_DIRECTORY]

OPTIONS:
    --dry-run       Show what would be done without making changes
    --verbose       Enable verbose output
    --resume        Resume from previous incomplete run
    --yes           Automatically answer yes to prompts (non-interactive mode)
    --help          Show this help message

ENVIRONMENT VARIABLES:
    GITHUB_TOKEN      Your GitHub personal access token (required)
    GITHUB_ORG        Target GitHub organization (optional, defaults to personal account)

EXAMPLES:
    # Dry run to see what would happen
    GITHUB_TOKEN=ghp_xxx GITHUB_ORG=myorg $0 --dry-run
    
    # Sync repositories to organization
    GITHUB_TOKEN=ghp_xxx GITHUB_ORG=myorg $0
    
    # Sync repositories automatically without prompts
    GITHUB_TOKEN=ghp_xxx GITHUB_ORG=myorg $0 --yes
    
    # Resume interrupted migration
    GITHUB_TOKEN=ghp_xxx GITHUB_ORG=myorg $0 --resume
    
    # Sync from specific directory with verbose output
    GITHUB_TOKEN=ghp_xxx GITHUB_ORG=myorg $0 --verbose /path/to/repos

GETTING YOUR GITHUB TOKEN:
    1. Go to https://github.com/settings/tokens
    2. Create a new classic token with these scopes:
       - repo (Full control of private repositories)
       - delete_repo (Delete repositories - optional)
       - user (Read user profile data)
       - admin:org (Full control of orgs - if using organization)
    3. Set the GITHUB_TOKEN environment variable with your token

NAMING CONVENTION:
    Since GitHub doesn't support subgroups, directory hierarchy is flattened:
    - christina/capture411/smarty/ai-cui-detector -> christina-capture411-smarty-ai-cui-detector
    - christina/capture411/homefront/console -> christina-capture411-homefront-console
    - christina/capture411/services/opportunity -> christina-capture411-services-opportunity

EOF
}

# Parse command line arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --dry-run)
            DRY_RUN=true
            shift
            ;;
        --verbose)
            VERBOSE=true
            shift
            ;;
        --resume)
            RESUME=true
            shift
            ;;
        --yes)
            YES=true
            shift
            ;;
        --help)
            show_help
            exit 0
            ;;
        -*)
            log_error "Unknown option: $1"
            show_help
            exit 1
            ;;
        *)
            # First non-option argument is the search directory
            if [[ -z "${SEARCH_DIR:-}" ]]; then
                SEARCH_DIR="$1"
            else
                log_error "Multiple directories specified. Use one directory only."
                exit 1
            fi
            shift
            ;;
    esac
done

# Run main function
main "${SEARCH_DIR:-.}"
