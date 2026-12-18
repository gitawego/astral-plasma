use astral_plasma::interfaces::cli::run_cli;

// A desktop helper should not spawn one runtime worker per logical CPU for a
// 5 ms clipboard query or a mostly-idle daemon. Blocking ports already run on
// the blocking pool, so a current-thread runtime keeps async I/O and timers
// responsive while eliminating ~24 idle worker threads per invocation.
#[tokio::main(flavor = "current_thread")]
async fn main() {
    // Every refusal in this codebase is written as a sentence for a person (a typed
    // error, never a debug dump). Printing `{:?}` would have shown
    // `Revoked { id: "…" }` instead of the sentence explaining the revocation.
    if let Err(error) = run_cli().await {
        eprintln!("{error}");
        std::process::exit(1);
    }
}
