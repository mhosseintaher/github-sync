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

# GitHub configuration
GITHUB_API_URL="https://api.github.com"
GITHUB_TOKEN="${GITHUB_TOKEN:-}"
GITHUB_ORG="${GITHUB_ORG:-}"
GITHUB_USERNAME="${GITHUB_USERNAME:-}"

# Script flags
DRY_RUN=false
VERBOSE=false
YES=false
BASE_DIR=""
PRE_CHECK=false
REMOTE_NAME="origin-backup"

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



# Check if repository has uncommitted or untracked changes
check_git_status() {
    local repo_path="$1"
    
    if ! pushd "$repo_path" &>/dev/null; then
        echo "Cannot access directory"
        return 1
    fi
    
    # Check if we have any commits at all
    if ! git rev-parse HEAD &>/dev/null; then
        popd &>/dev/null
        echo "No commits found (empty repository)"
        return 1
    fi
    
    # Use git status --porcelain for more reliable checking
    local status_output
    status_output=$(git status --porcelain 2>/dev/null)
    
    if [[ -n "$status_output" ]]; then
        # Parse the output to give specific reasons
        local has_staged=false
        local has_modified=false
        local has_untracked=false
        local untracked_files=()
        
        while IFS= read -r line; do
            local index_status="${line:0:1}"
            local work_status="${line:1:1}"
            local filename="${line:3}"
            
            if [[ "$index_status" != " " && "$index_status" != "?" ]]; then
                has_staged=true
            fi
            if [[ "$work_status" != " " && "$work_status" != "?" ]]; then
                has_modified=true
            fi
            if [[ "$index_status" == "?" ]]; then
                has_untracked=true
                untracked_files+=("$filename")
            fi
        done <<< "$status_output"
        
        local reason=""
        if [[ "$has_staged" == true ]]; then
            reason="Staged changes detected"
        elif [[ "$has_modified" == true ]]; then
            reason="Uncommitted changes detected"
        elif [[ "$has_untracked" == true ]]; then
            reason="Untracked files detected: ${untracked_files[*]}"
        else
            reason="Repository has pending changes"
        fi
        
        popd &>/dev/null
        echo "$reason"
        return 1
    fi
    
    # Check if we're ahead of remote (only if we have a remote)
    local local_commit remote_commit
    local_commit=$(git rev-parse HEAD 2>/dev/null)
    remote_commit=$(git rev-parse @{u} 2>/dev/null || echo "")
    
    if [[ -n "$remote_commit" ]] && [[ "$local_commit" != "$remote_commit" ]]; then
        local behind
        behind=$(git rev-list --count @{u}..HEAD 2>/dev/null || echo "0")
        
        if [[ "$behind" -gt 0 ]]; then
            popd &>/dev/null
            echo "Local branch is $behind commits ahead of remote"
            return 1
        fi
    fi
    
    popd &>/dev/null
    return 0
}

# Pre-check all repositories for issues before processing
pre_check_repositories() {
    local search_dir="${1:-.}"
    log_info "Running pre-check on all repositories..."
    
    if [[ ! -f "$REPO_MAP_FILE" ]]; then
        log_error "Repository map file not found: $REPO_MAP_FILE"
        return 1
    fi
    
    local repo_map
    repo_map=$(cat "$REPO_MAP_FILE")
    
    local total_repos
    total_repos=$(echo "$repo_map" | jq length)
    
    local clean_repos=()
    local problematic_repos=()
    local skip_reasons=()
    
    log_info "Checking $total_repos repositories for issues..."
    echo
    
    for i in $(seq 0 $((total_repos - 1))); do
        local repo_entry
        repo_entry=$(echo "$repo_map" | jq ".[$i]")
        
        local local_path
        local_path=$(echo "$repo_entry" | jq -r '.local_path')
        
        local github_repo_name
        github_repo_name=$(generate_github_repo_name "$local_path" "$search_dir")
        
        printf "Checking %d/%d: %s -> %s ... " $((i + 1)) "$total_repos" "$local_path" "$github_repo_name"
        
        # Check git status
        local git_status_result
        git_status_result=$(check_git_status "$local_path")
        if [[ $? -ne 0 ]]; then
            printf "${RED}SKIP${NC}\n"
            problematic_repos+=("$local_path")
            skip_reasons+=("$git_status_result")
        else
            printf "${GREEN}OK${NC}\n"
            clean_repos+=("$local_path")
        fi
    done
    
    echo
    log_success "Pre-check completed!"
    
    # Report results
    if [[ ${#clean_repos[@]} -gt 0 ]]; then
        log_success "Clean repositories (${#clean_repos[@]}): Will be migrated"
        if [[ $VERBOSE == true ]]; then
            for repo in "${clean_repos[@]}"; do
                log_info "  ✅ $repo"
            done
        fi
    fi
    
    echo
    
    if [[ ${#problematic_repos[@]} -gt 0 ]]; then
        log_warning "Problematic repositories (${#problematic_repos[@]}): Will be skipped"
        for i in "${!problematic_repos[@]}"; do
            log_warning "  ❌ ${problematic_repos[$i]}: ${skip_reasons[$i]}"
        done
        
        echo
        log_error "Migration aborted due to problematic repositories."
        log_error "Fix these issues before running the migration:"
        echo
        for i in "${!problematic_repos[@]}"; do
            log_error "  Fix: ${problematic_repos[$i]}"
            log_error "       Issue: ${skip_reasons[$i]}"
        done
        echo
        
        # If this is a standalone pre-check, exit here
        if [[ "$PRE_CHECK" == true ]]; then
            log_info "Pre-check completed. Fix the issues above and try again."
            return 1
        fi
        
        # In normal mode, always abort when there are problems
        log_error "All repositories must be clean before migration can proceed."
        return 1
    else
        log_success "All repositories are clean and ready for migration!"
        
        # If this is a standalone pre-check, exit here
        if [[ "$PRE_CHECK" == true ]]; then
            return 0
        fi
    fi
    
    return 0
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
    local search_path="$2"
    
    # Get absolute paths for consistent handling
    local abs_repo
    abs_repo=$(cd "$repo_path" 2>/dev/null && pwd || echo "$repo_path")
    
    local rel_path
    
    if [[ -n "$BASE_DIR" ]]; then
        # Use specified base directory - calculate path relative to base directory
        local effective_base
        effective_base=$(cd "$BASE_DIR" 2>/dev/null && pwd || echo "$BASE_DIR")
        
        if [[ $VERBOSE == true ]]; then
            log_info "Using specified base directory: $effective_base"
        fi
        
        # Get path relative to base directory
        rel_path="${abs_repo#$effective_base/}"
        
        # If repo is not under base directory, fall back to basename
        if [[ "$rel_path" == "$abs_repo" ]]; then
            log_warning "Repository $repo_path is outside base directory $BASE_DIR"
            rel_path=$(basename "$repo_path")
        fi
    else
        # Original logic - use search path as base
        local search_base
        search_base=$(cd "$search_path" 2>/dev/null && pwd || echo "$search_path")
        
        # Get relative path from search directory
        rel_path="${abs_repo#$search_base/}"
        
        # If paths are the same, it means repo is in search directory
        if [[ "$rel_path" == "$abs_repo" ]]; then
            rel_path=$(basename "$repo_path")
        fi
        
        # If the relative path doesn't include directory structure (single dir name),
        # and we're not at the root level, include the immediate parent directory
        if [[ "$rel_path" == "$(basename "$repo_path")" ]] && [[ "$search_base" != "$abs_repo" ]]; then
            local parent_dir=$(basename "$search_base")
            rel_path="${parent_dir}/${rel_path}"
        fi
    fi
    
    # Convert path to GitHub-friendly repository name
    # Replace directory separators with underscores and clean up
    local repo_name
    repo_name=$(echo "$rel_path" | tr '/' '_' | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9_-]/_/g' | sed 's/__*/_/g' | sed 's/^_//; s/_$//')
    
    # Ensure it's a valid GitHub repo name (no leading/trailing underscores, max length)
    repo_name=$(echo "$repo_name" | sed 's/^_*//; s/_*$//')
    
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
    
    # Check git status before proceeding
    local git_status_result
    git_status_result=$(check_git_status "$local_path")
    if [[ $? -ne 0 ]]; then
        log_skip "Repository: $local_path ($git_status_result)"
        return 1
    fi
    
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
    
    # Check if remote already exists and remove it
    if git remote get-url "$REMOTE_NAME" &>/dev/null; then
        log_info "Removing existing remote: $REMOTE_NAME"
        git remote remove "$REMOTE_NAME"
    fi
    
    # Add GitHub remote with specified name (preserving original origin)
    log_info "Adding GitHub remote as '$REMOTE_NAME': $ssh_url"
    if git remote get-url origin &>/dev/null; then
        log_info "Preserving existing 'origin' remote"
    fi
    git remote add "$REMOTE_NAME" "$ssh_url"
    
    # Get all local and remote branches
    local all_branches=()
    while IFS= read -r branch; do
        if [[ -n "$branch" ]]; then
            all_branches+=("$branch")
        fi
    done < <(git branch -a | grep -v HEAD | sed 's/^\* //; s/^  //; s/remotes\/origin\///g' | sort -u)
    
    log_info "Found branches: ${all_branches[*]}"
    
    # Determine main branch (main, master, or first branch)
    local main_branch=""
    for branch in "${all_branches[@]}"; do
        if [[ "$branch" == "main" || "$branch" == "master" ]]; then
            main_branch="$branch"
            break
        fi
    done
    
    if [[ -z "$main_branch" ]]; then
        main_branch="${all_branches[0]}"
    fi
    
    local pushed_branches=()
    local failed_branches=()
    
    # Push main branch first
    if [[ -n "$main_branch" ]]; then
        log_info "Pushing main branch: $main_branch to $REMOTE_NAME"
        if git checkout "$main_branch" &>/dev/null && git push -u "$REMOTE_NAME" "$main_branch" 2>&1; then
            pushed_branches+=("$main_branch")
            log_success "Pushed branch: $main_branch to $REMOTE_NAME"
        else
            failed_branches+=("$main_branch")
            log_warning "Failed to push branch: $main_branch to $REMOTE_NAME"
        fi
    fi
    
    # Push all other branches
    for branch in "${all_branches[@]}"; do
        if [[ "$branch" != "$main_branch" ]] && [[ "$branch" != "origin/$main_branch" ]]; then
            log_info "Pushing branch: $branch to $REMOTE_NAME"
            
            # Check out the branch (create local tracking branch if it's a remote branch)
            local local_branch="$branch"
            if [[ "$branch" == origin/* ]]; then
                local_branch="${branch#origin/}"
                if ! git checkout -b "$local_branch" "$branch" &>/dev/null; then
                    git checkout "$local_branch" &>/dev/null
                fi
            else
                git checkout "$branch" &>/dev/null
            fi
            
            if git push "$REMOTE_NAME" "$local_branch" 2>&1; then
                pushed_branches+=("$local_branch")
                log_success "Pushed branch: $local_branch to $REMOTE_NAME"
            else
                failed_branches+=("$local_branch")
                log_warning "Failed to push branch: $local_branch to $REMOTE_NAME"
            fi
        fi
    done
    
    popd &>/dev/null
    
    log_success "Migration completed for: $local_path"
    if [[ ${#pushed_branches[@]} -gt 0 ]]; then
        log_info "Successfully pushed branches: ${pushed_branches[*]}"
    fi
    
    if [[ ${#failed_branches[@]} -gt 0 ]]; then
        log_warning "Failed to push branches: ${failed_branches[*]}"
    fi
    
    if [[ ${#pushed_branches[@]} -eq 0 ]]; then
        log_warning "No branches were successfully pushed"
        return 1
    fi
    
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
    
    log_info "Processing $total_repos repositories..."
    
    local success_count=0
    local skip_count=0
    
    for i in $(seq 0 $((total_repos - 1))); do
        local repo_entry
        repo_entry=$(echo "$repo_map" | jq ".[$i]")
        
        local local_path
        local_path=$(echo "$repo_entry" | jq -r '.local_path')
        
        log_info "Processing repository $((i + 1))/$total_repos: $local_path"
        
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
    if [[ $skip_count -gt 0 ]]; then
        log_warning "Skipped: $skip_count repositories (see $SKIP_FILE)"
    fi
}

# Main execution function
main() {
    local search_dir="${1:-.}"
    
    # Handle existing log files - ask user before deleting
    local files_exist=false
    local existing_files=()
    
    if [[ -f "$LOG_FILE" ]]; then
        files_exist=true
        existing_files+=("$LOG_FILE")
    fi
    if [[ -f "$SKIP_FILE" ]]; then
        files_exist=true
        existing_files+=("$SKIP_FILE")
    fi
    if [[ -f "$REPO_MAP_FILE" ]]; then
        files_exist=true
        existing_files+=("$REPO_MAP_FILE")
    fi
    
    if [[ "$files_exist" == true ]]; then
        log_warning "Found existing log files from previous runs:"
        for file in "${existing_files[@]}"; do
            log_warning "  - $file"
        done
        
        if [[ "$YES" == false ]]; then
            log_warning "Starting fresh will delete these files."
            read -p "Delete existing log files and start fresh? (y/N): " -n 1 -r
            echo
            if [[ ! $REPLY =~ ^[Yy]$ ]]; then
                log_info "Migration cancelled by user."
                return 0
            fi
        else
            log_warning "Auto-deleting existing log files (--yes flag used)"
        fi
        
        # Delete the files
        for file in "${existing_files[@]}"; do
            rm -f "$file"
            log_info "Deleted: $file"
        done
        log_success "Starting fresh - all previous log files deleted"
    fi
    
    # Initialize fresh log files
    local timestamp=$(date -Iseconds)
    echo "=== MIGRATION STARTED: $timestamp ===" > "$LOG_FILE"
    
    log_info "GitHub Repository Sync Script Starting..."
    log_info "Search directory: $search_dir"
    if [[ -n "$BASE_DIR" ]]; then
        log_info "Base directory for naming: $BASE_DIR"
    fi
    log_info "Remote name for GitHub: $REMOTE_NAME"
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
    
    # Run pre-check to identify issues before processing
    if ! pre_check_repositories "$search_dir"; then
        return 1
    fi
    
    # If this was a standalone pre-check, exit here
    if [[ "$PRE_CHECK" == true ]]; then
        log_info "Pre-check completed. Use the script without --pre-check to run the migration."
        return 0
    fi
    
    # Ask for final confirmation (unless --yes or --dry-run)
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
    
    Features:
    - Smart directory structure preservation using underscores (_) for path separation
    - Preserves existing dashes (-) and underscores (_) in folder names
    - Intelligent base directory handling for consistent naming
    - Comprehensive git status checking (aborts migration if any repo has issues)
    - Pushes ALL branches (local and remote tracking branches)
    - Always starts fresh - prompts to delete existing log files (or auto-deletes with --yes)
    - Detailed skip logging with specific reasons
    - All repositories are created as private by default
    - SSH is used for Git operations
    - Preserves existing 'origin' remote, adds GitHub as configurable remote (default: origin-backup)

    - Dry-run mode for testing before actual sync

USAGE:
    $0 [OPTIONS] [SEARCH_DIRECTORY]

OPTIONS:
    --dry-run       Show what would be done without making changes
    --verbose       Enable verbose output
    --yes           Automatically answer yes to prompts (non-interactive mode)
    --base-dir DIR  Use DIR as base directory for repository naming (instead of search directory)
    --pre-check     Only check repositories for issues, don't migrate (aborts if any issues found)
    --remote-name NAME  Use NAME as remote name for GitHub (default: origin-backup)
    --help          Show this help message

ENVIRONMENT VARIABLES:
    GITHUB_TOKEN      Your GitHub personal access token (required)
    GITHUB_ORG        Target GitHub organization (optional, defaults to personal account)

EXAMPLES:
    # Dry run to see what would happen
    GITHUB_TOKEN=ghp_xxx GITHUB_ORG=myorg $0 --dry-run
    
    # Sync repositories to organization
    GITHUB_TOKEN=ghp_xxx GITHUB_ORG=myorg $0
    
    # Sync repositories automatically without prompts (auto-deletes old logs)
    GITHUB_TOKEN=ghp_xxx GITHUB_ORG=myorg $0 --yes
    
    # Sync specific subdirectory (includes parent in name)
    GITHUB_TOKEN=ghp_xxx GITHUB_ORG=myorg $0 ./academy --yes --verbose
    # Results: academy_legecy_app, academy_new-project
    
    # Sync from parent directory (preserves full hierarchy)
    cd parent && GITHUB_TOKEN=ghp_xxx GITHUB_ORG=myorg $0 ./code/academy --yes
    # Results: code_academy_legecy_app, code_academy_new-project
    
    # Sync from specific directory with verbose output
    GITHUB_TOKEN=ghp_xxx GITHUB_ORG=myorg $0 --verbose /path/to/repos
    
    # Use custom base directory for clean naming
    GITHUB_TOKEN=ghp_xxx GITHUB_ORG=myorg $0 --base-dir ~/code ./academy --yes
    # Scans ./academy but names repos relative to ~/code
    # Result: academy_legecy_app (instead of just legecy_app)
    
    # Scan deeper but use higher-level base for context
    GITHUB_TOKEN=ghp_xxx GITHUB_ORG=myorg $0 --base-dir ~/projects ~/projects/team/backend --yes
    # Result: team_backend_api, team_backend_services
    
    # Pre-check repositories to see issues before migration
    GITHUB_TOKEN=ghp_xxx GITHUB_ORG=myorg $0 --pre-check ./academy --verbose
    # Shows all problematic repos upfront, then exits
    
    # Use custom remote name instead of default origin-backup
    GITHUB_TOKEN=ghp_xxx GITHUB_ORG=myorg $0 --remote-name github-backup ./academy --yes
    # Preserves 'origin', adds GitHub as 'github-backup'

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
    - christina/capture411/smarty/ai-cui-detector -> christina_capture411_smarty_ai-cui-detector
    - christina/capture411/homefront/console -> christina_capture411_homefront_console
    - christina/capture411/services/opportunity -> christina_capture411_services_opportunity
    
    BASE DIRECTORY HANDLING:
    - Default behavior: Uses search directory as base for naming
      ./academy/legecy_app -> academy_legecy_app
      ./academy/new-project -> academy_new-project
    - With --base-dir: Uses specified directory as base for naming
      --base-dir ~/code searching ./academy/legecy_app -> academy_legecy_app
      --base-dir ~/projects searching ~/projects/team/app -> team_app
    
    FORMATTING RULES:
    - Directory separators (/) are replaced with underscores (_)
    - Existing dashes (-) and underscores (_) in folder names are preserved
    - Names are converted to lowercase
    - Invalid characters are replaced with underscores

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
        --yes)
            YES=true
            shift
            ;;
        --base-dir)
            if [[ -n "${2:-}" ]] && [[ ! "$2" =~ ^- ]]; then
                BASE_DIR="$2"
                shift 2
            else
                log_error "--base-dir requires a directory path"
                exit 1
            fi
            ;;
        --pre-check)
            PRE_CHECK=true
            shift
            ;;
        --remote-name)
            if [[ -n "${2:-}" ]] && [[ ! "$2" =~ ^- ]]; then
                REMOTE_NAME="$2"
                shift 2
            else
                log_error "--remote-name requires a remote name"
                exit 1
            fi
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
