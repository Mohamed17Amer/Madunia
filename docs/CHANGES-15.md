# v7.2 — subscriptions (manual, platform owner activates)

Decision (31 Dec): plans for apartments and buildings; payment is manual (InstaPay / wallet to the
platform owner, who activates); when a subscription ends and the grace days pass the place becomes
read only; a free trial starts when the owner turns the subscription on. **Only places the platform
owner marks as "needs a subscription" are affected** — everyone else keeps working as before.

## Data
- `plans/{id}`: name, scope (apartment | building), price, months, maxResidents / maxApartments
  (0 = no limit), features (lines), active, order. Editable any time.
- `apartments/{id}.sub` and `buildings/{id}.sub`: required, planId/planName, startsAt, endsAt,
  trialEndsAt, graceDays, maxResidents/maxApartments (copied from the plan), updatedByName.
- `subPayments/{id}`: every activation/renewal with amount, method, months, from → to.
- `subRequests/{id}`: customers asking to subscribe / renew.
- `platform/subscriptions`: InstaPay, wallet, WhatsApp, note, default trial and grace days.
- Rules: only the platform owner (signed in through the v7 server) can change `sub`, plans,
  payments, settings; anyone signed in can send a request.

## App
- Platform console → "Subscriptions": customers (filters: need a subscription / ending soon /
  expired / exempt / all), requests, plans, settings. Per place: require (starts the trial) or
  exempt, give a trial, activate / renew a plan (renewal continues after the last paid day and
  records the payment), stop, payments history.
- Manager / building owner: "Subscription" page (More page, building management bar): status,
  plans, how to pay, "send a request" (also opens WhatsApp to the owner).
- Banner on apartment / building screens when the trial or plan ends within 7 days, in grace, or
  expired. Read only: manager powers and given powers are off (AptData.can / canManage), building
  management sheets do not open.
- Apartment plans with a resident cap block adding more residents.
- Tests: `test/subscription_test.dart`.

## Not done
- Read only is enforced in the app; the rules do not block writes of an expired place yet (stage 2).
- Not tried on a phone.
