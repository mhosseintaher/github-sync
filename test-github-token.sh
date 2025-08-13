#!/bin/bash

# Simple GitHub Token Test Script
# Usage: GITHUB_TOKEN=your_token ./test-github-token.sh

GITHUB_TOKEN="${GITHUB_TOKEN:-}"
GITHUB_ORG="${GITHUB_ORG:-}"



if [[ -z "$GITHUB_TOKEN" ]]; then
    echo "❌ Error: GITHUB_TOKEN environment variable is required"
    echo "Get your token from: https://github.com/settings/tokens"
    echo "Required scopes: repo, user, delete_repo (optional), admin:org (if using org)"
    echo ""
    echo "Usage: GITHUB_TOKEN=ghp_xxxxxxxxxxxx ./test-github-token.sh"
    exit 1
fi

echo "🔍 Testing GitHub API connection..."

response=$(curl -s -H "Authorization: token $GITHUB_TOKEN" "https://api.github.com/user")

if echo "$response" | jq -e '.login' &>/dev/null; then
    username=$(echo "$response" | jq -r '.login')
    name=$(echo "$response" | jq -r '.name // "No name set"')
    echo "✅ Success! Connected to GitHub as:"
    echo "   Username: $username"
    echo "   Name: $name"
    
    # Test organization access if specified
    if [[ -n "$GITHUB_ORG" ]]; then
        echo ""
        echo "🔍 Testing organization access..."
        org_response=$(curl -s -H "Authorization: token $GITHUB_TOKEN" "https://api.github.com/orgs/$GITHUB_ORG")
        
        if echo "$org_response" | jq -e '.login' &>/dev/null; then
            echo "✅ Organization access confirmed: $GITHUB_ORG"
        else
            echo "❌ Cannot access organization: $GITHUB_ORG"
            echo "Make sure you have access and the token has admin:org scope"
        fi
    fi
    
    echo ""
    echo "🚀 Your token is working! You can now use the main sync script:"
    if [[ -n "$GITHUB_ORG" ]]; then
        echo "   GITHUB_TOKEN=$GITHUB_TOKEN GITHUB_ORG=$GITHUB_ORG ./github-sync.sh --dry-run"
    else
        echo "   GITHUB_TOKEN=$GITHUB_TOKEN ./github-sync.sh --dry-run"
    fi
else
    echo "❌ Failed to connect to GitHub API"
    echo "Response: $response"
    echo ""
    echo "Common issues:"
    echo "- Invalid token"
    echo "- Missing required scopes (repo, user)"
    echo "- Token expired"
    exit 1
fi
