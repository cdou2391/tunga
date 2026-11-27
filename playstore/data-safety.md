# Data safety form answers

For Play Console → Policy → App content → Data safety. Based on what the code sends off the phone as of 0.59.0: exchange rates, Shorebird update checks, and place names when turned on. Nothing else leaves the device.

Play counts data as **collected** only when it's sent off the device. Data that tunga reads and keeps on the phone (SMS, transactions, contacts picked, location of merchant places) isn't collected in Play's sense, so it isn't declared. The privacy policy still describes all of it.

## Data collection and security

| Question | Answer |
|---|---|
| Does your app collect or share any of the required user data types? | **Yes** (for the two items below) |
| Is all of the user data collected by your app encrypted in transit? | **Yes** (HTTPS) |
| Which of the following methods of account creation does your app support? | **My app does not allow users to create an account** |
| Do you provide a way for users to request that their data is deleted? | **No**. Nothing is kept on a server; the policy says how to delete everything on the phone. |

## Data types

### Location → Precise location

Declared because, with place names turned on, the coordinates of a saved merchant place are sent to the phone's geocoding service to get a street or area name.

| Question | Answer |
|---|---|
| Collected | **Yes** |
| Shared | **No** (sent to a service provider to do it for tunga, which Play doesn't count as sharing) |
| Processed ephemerally | **Yes** (used for the lookup only; tunga's server receives nothing) |
| Required or optional | **Users can choose whether this data is collected** (place names are off until turned on) |
| Purpose | **App functionality** |

### Device or other IDs

Declared because Shorebird's update check sends a random install identifier.

| Question | Answer |
|---|---|
| Collected | **Yes** |
| Shared | **No** (Shorebird is a service provider) |
| Processed ephemerally | **No** |
| Required or optional | **Data collection is required** |
| Purpose | **App functionality** (delivering app updates) |

## Not declared, and why

| Data | Why it isn't declared |
|---|---|
| SMS and notifications | Read and kept only on the phone |
| Financial info (transactions, balances, budgets, goals, loans) | Kept only on the phone, encrypted |
| Contacts | One picked contact's name and number, kept only on the phone |
| Approximate or precise location for merchant places | Kept only on the phone (only place names leave it, declared above) |
| Photos and videos | The camera reads a QR code; nothing is saved |
| App activity, crash logs, diagnostics | No analytics or crash reporting |
| Exchange-rate requests | No user data is sent: the request is the same for everyone |

## Security practices shown on the listing

- Data is encrypted in transit.
- No independent security review badge (leave unchecked).

## If this changes

Update this form before releasing anything that sends new data off the phone: crash reporting, analytics, cloud backup or sync, an account, or a new web service.
