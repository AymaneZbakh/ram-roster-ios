# Phone numbers of the crew

A person fills in a card once: name and email from the RAM login (locked), phone number typed. Colleagues on the same duty who use the app see it when they tap the name. Numbers can also be added by hand; those never leave the phone.

## How a card travels

1. For each flight in the next 31 days the phone takes the flight's name and its whole crew list, and works out a lock from them (`Sources/CrewLock.swift`). Everybody on the flight gets the same lock without exchanging anything.
2. The card is filled up to a fixed length, locked with AES-GCM, and left in the service under a code (the slot).
3. The others ask for the same slot and open the card. A card is only shown if its crew number is on that very duty.

The service (`service/worker.js`) sees slots, locked cards, the day each one ends and, like any website, the internet address of a call, which it does not store. It erases a card the day after the duty. Turning sharing off, deleting the card or signing out removes it at once, or at the next connection.

## Limits to know

- Whoever has a flight's whole crew list can work out its lock. That is the crew, but also RAM's planning. Working it out is slow on purpose, which protects a full crew well and a session of two or three people less.
- It only works if RAM gives everybody on a flight the same crew list. Not confirmed yet: test with one colleague first.
- After a crew change the lock changes. Each phone moves its card at its next refresh.
- A colleague can save a number in their own contacts. Nobody can take that back.

## Putting it online (not done)

Needs a Cloudflare account and Wrangler 4.36 or later. In `service/`:

1. `npx wrangler d1 create roster-crew`, then write the id it gives in `wrangler.toml`.
2. `npx wrangler d1 execute roster-crew --remote --file schema.sql`
3. `npx wrangler deploy`
4. Write the address it gives in `project.yml` as `CrewServiceAddress`. When there is a page to get the app, write it as `InvitationAddress`.

Until step 4 the app offers no card and says nothing about sharing. Check of the service: `node --test service/test.mjs`.
