#!/usr/bin/env bash

mkdir -p /tmp/coc-test/{js,ts,rust/src,py,sh,sql}

# 1. JavaScript (needs jsconfig.json or package.json to index across files)
cat << 'EOF' > /tmp/coc-test/js/package.json
{ "name": "js-test", "type": "module" }
EOF
cat << 'EOF' > /tmp/coc-test/js/helper.js
/** @param {string} name */
export function greetUser(name) { return `Hello, ${name}`; }
EOF
cat << 'EOF' > /tmp/coc-test/js/index.js
import { greetUser } from './helper.js';
// Test: type `greet` or `greetUser(` below
EOF

# 2. TypeScript (needs tsconfig.json)
cat << 'EOF' > /tmp/coc-test/ts/tsconfig.json
{ "compilerOptions": { "target": "ES2022", "module": "ESNext", "strict": true } }
EOF
cat << 'EOF' > /tmp/coc-test/ts/types.ts
export interface UserProfile { id: number; email: string; }
export function fetchProfile(id: number): UserProfile { return { id, email: "a@b.com" }; }
EOF
cat << 'EOF' > /tmp/coc-test/ts/main.ts
import { fetchProfile } from './types';
const p = fetchProfile(1);
// Test: type `p.` below to verify cross-file property completion
EOF

# 3. Rust (needs Cargo.toml; run `cargo check` once if rust-analyzer is slow to index)
cat << 'EOF' > /tmp/coc-test/rust/Cargo.toml
[package]
name = "rust_test"
version = "0.1.0"
edition = "2021"
EOF
cat << 'EOF' > /tmp/coc-test/rust/src/utils.rs
pub struct Config { pub port: u16, pub host: String }
pub fn default_config() -> Config { Config { port: 8080, host: "localhost".into() } }
EOF
cat << 'EOF' > /tmp/coc-test/rust/src/main.rs
mod utils;
fn main() {
    let cfg = utils::default_config();
    // Test: type `cfg.` below
}
EOF

# 4. Python (requires coc-pyright enabled)
cat << 'EOF' > /tmp/coc-test/py/pyproject.toml
[project]
name = "py-test"
version = "0.1.0"
EOF
cat << 'EOF' > /tmp/coc-test/py/models.py
class Account:
    def __init__(self, balance: float) -> None:
        self.balance = balance
EOF
cat << 'EOF' > /tmp/coc-test/py/app.py
from models import Account
acc = Account(100.0)
# Test: type `acc.` below
EOF

# 5. Shell (bash-language-server follows `# shellcheck source=...` directives)
cat << 'EOF' > /tmp/coc-test/sh/lib.sh
export APP_ENV="production"
log_info() { echo "[INFO] $1"; }
EOF
cat << 'EOF' > /tmp/coc-test/sh/run.sh
#!/usr/bin/env bash
# shellcheck source=./lib.sh
source "$(dirname "$0")/lib.sh"
# Test: type `log_` or `$APP_` below
EOF

# 6. SQL (coc-sql checks SQL syntax/keywords; cross-table completion requires a live DB connection)
cat << 'EOF' > /tmp/coc-test/sql/schema.sql
CREATE TABLE users (id SERIAL PRIMARY KEY, username TEXT NOT NULL);
SELECT id, username FROM users WHERE username = 'admin';
EOF

cat << 'EOF'
How to Verify Each Language Inside Vim

1. Check Extension Status First:
	• Open Vim and run :CocList extensions to confirm every extension shows a * (active) next to it.
	• Run :CocInfo if a server fails to start—it prints the exact stderr log for that language server.
2. Test Cross-File Autocomplete & Navigation:
	• Open each entry file (index.js, main.ts, src/main.rs, app.py, run.sh) from inside its subfolder (e.g., cd /tmp/coc-test/ts && vim main.ts).
	• Completion: Go to the // Test: line, enter Insert mode (o), and type the trigger prefix (p., cfg., acc., log_). Your CoC popup menu should appear—press <Tab> to highlight and <Enter> to confirm.
	• Cross-File Go-To-Definition (gd): Place your cursor on greetUser, fetchProfile, default_config, Account, or log_info and press gd. Vim should jump directly into the imported sibling file.
	• Hover Docs (K): Place your cursor on any imported function/struct and press K to verify type signatures appear in a floating window.
3. Note on SQL (coc-sql):
	• Unlike JS/TS/Rust/Python, coc-sql provides SQL syntax diagnostics and keyword completion out of the box, not cross-file schema awareness unless connected to a live database (or using dbext's <C-x><C-o> omni-completion against your PostgreSQL instance).
EOF
