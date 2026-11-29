use rust_browser_core::extensions::manager::ExtensionManager;
use std::{env, path::Path, process};

fn usage() {
    eprintln!(
        "RustBrowser CLI\n\
         \n\
         Usage:\n\
           rustbrowser-cli install <archive.zip|archive.crx> [extensions-dir]\n\
           rustbrowser-cli list [extensions-dir]\n\
           rustbrowser-cli enable  <name> [extensions-dir]\n\
           rustbrowser-cli disable <name> [extensions-dir]\n\
           rustbrowser-cli remove  <name> [extensions-dir]\n\
         \n\
         Default extensions directory: ./extensions\n\
         Supports ZIP and CRX3 (CRX2 is rejected). Signatures are not verified."
    );
}

fn manager(root: Option<String>) -> ExtensionManager {
    ExtensionManager::new(root.unwrap_or_else(|| "extensions".into())).unwrap_or_else(|e| {
        eprintln!("Error: {e}");
        process::exit(2);
    })
}

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    let Some(cmd) = args.first() else {
        usage();
        return;
    };

    match cmd.as_str() {
        "install" => {
            if args.len() < 2 {
                usage();
                process::exit(2);
            }
            let mgr = manager(args.get(2).cloned());
            match mgr.install(Path::new(&args[1])) {
                Ok(e) => println!("Installed: {} v{}", e.name, e.version),
                Err(e) => {
                    eprintln!("Install failed: {e}");
                    process::exit(1);
                }
            }
        }
        "list" => {
            let mgr = manager(args.get(1).cloned());
            match mgr.installed() {
                Ok(list) if list.is_empty() => println!("No extensions installed."),
                Ok(list) => {
                    for e in list {
                        let state = mgr.state(&e.name).unwrap_or_default();
                        let status = if state.enabled { "enabled" } else { "disabled" };
                        println!("{status}\t{}\tv{}\t{}", e.name, e.version, e.description);
                    }
                }
                Err(e) => {
                    eprintln!("Error: {e}");
                    process::exit(1);
                }
            }
        }
        "enable" | "disable" => {
            if args.len() < 2 {
                usage();
                process::exit(2);
            }
            let mgr = manager(args.get(2).cloned());
            let name = &args[1];
            let enable = cmd == "enable";
            if let Err(e) = mgr.set_enabled(name, enable) {
                eprintln!("Error: {e}");
                process::exit(1);
            }
            println!("{}: {name}", if enable { "Enabled" } else { "Disabled" });
        }
        "remove" => {
            if args.len() < 2 {
                usage();
                process::exit(2);
            }
            let mgr = manager(args.get(2).cloned());
            let name = &args[1];
            match mgr.remove(name) {
                Ok(true) => println!("Removed {name}"),
                Ok(false) => {
                    eprintln!("Not found: {name}");
                    process::exit(1);
                }
                Err(e) => {
                    eprintln!("Error: {e}");
                    process::exit(1);
                }
            }
        }
        "help" | "-h" | "--help" => usage(),
        _ => {
            usage();
            process::exit(2);
        }
    }
}
