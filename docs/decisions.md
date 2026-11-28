# Decisions

| ID | Decision | Why | Alternative rejected |
| --- | --- | --- | --- |
| K1.1 | Kompass is its own repo and database (`KOMPASS_DB`), reading Slussen's Bronze and Gold | Slussen's results stay separate and proven; rollback is one `DROP DATABASE` | AI objects inside `ECOM_DB` |
| K1.2 | One owner role, `KOMPASS_DEPLOYER`, mapped to `ALL` in Slussen's `MARKET_ACCESS` | Builds marts across markets; RAP_MARKET hides Gold from unmapped roles | Granting analysts' roles to the deployer |
| K1.3 | CI connects with a key-pair service user; the key lives only in GitHub secrets | No passwords, nothing in the repo, nothing in the agent's hands | Personal credentials in CI |
| K1.4 | Deploy files are applied once each and tracked by checksum; edits to an applied file fail | Reruns never repeat paid AI work by accident | Rerunning every file on every deploy |
| K1.5 | Analysts get no access to `KOMPASS_DB` until RAP_MARKET is attached to its tables | Fail closed while the layer is built | Granting reads first, policy later |
| K1.6 | Every commit is authored by the owner; CI fails on Claude attribution | Contributors stay the owner's alone | — |
