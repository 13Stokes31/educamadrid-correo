// Servidor de correo falso, para probar Buzón entero sin cuentas reales. Lo usa
// `tool/bridge_test.dart`. Al arrancar escribe sus dos puertos (IMAP y SMTP) y después
// hace caso a lo que se le escribe:
//   nuevo <asunto>   llega un mensaje a Entrada
//   cortar           se queda sin red
//   volver           recupera la red
//   clave <texto>    cambia la contraseña que acepta
//   ver              escribe cuántas entradas ha habido y qué hay en cada carpeta
// Usuario: cualquiera. Contraseña: `ficticia`.
use correo_core::api;

#[allow(dead_code)]
#[path = "../src/fake.rs"]
mod fake;

use std::io::{stdin, stdout, Write};

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let text = |i: usize, usual: &str| args.get(i).map_or(usual, |a| a).to_owned();
    let port = |i: usize| text(i, "0").parse().expect("un puerto");
    let fake = fake::Fake::start(&text(1, "127.0.0.1"), port(2), port(3));
    fake.change(|s| {
        for i in 1..=3 {
            s.mailbox("INBOX")
                .add(fake::letter(&format!("Mensaje {i}")), i < 3);
        }
    });
    println!("{} {}", fake.imap, fake.smtp);
    for line in stdin().lines().map_while(Result::ok) {
        let (order, rest) = line.split_once(' ').unwrap_or((&line, ""));
        match order {
            "nuevo" => drop(fake.change(|s| s.mailbox("INBOX").add(fake::letter(rest), false))),
            "cortar" => fake.state().down = true,
            "volver" => fake.state().down = false,
            "clave" => {
                fake.state().password = rest.into();
                // Hay que volver a entrar.
                fake.state().down = true;
                std::thread::sleep(std::time::Duration::from_millis(200));
                fake.state().down = false;
            }
            "ver" => {
                let state = fake.state();
                print!("entradas={}", state.logins);
                for m in &state.mailboxes {
                    let mails = m.mails.iter();
                    let mails: Vec<_> = mails
                        .map(|m| format!("{}{}", m.uid, if m.seen { "" } else { "*" }))
                        .collect();
                    print!(" {}=[{}]", m.path, mails.join(","));
                }
                println!(" enviados={}", state.delivered.len());
            }
            _ => println!("No entiendo «{order}»."),
        }
        let _ = stdout().flush();
    }
}
