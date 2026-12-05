# NFL Roster Updater

A web app for the NFL commissioner to manage team rosters, contracts and draft picks, and flag teams that go over the salary cap.

**Team:** Logan Miller and Brady Bowers

## Components

- Tomcat 10.1 (Jakarta Servlet 6.0), Java 21
- Maven (wrapper included), VS Code
- JSP
- XML data with XSD and DTD validation
- XSLT

## Running (VS Code)

**One-time setup**

1. Install a JDK (21 or newer) and set the `JAVA_HOME` environment variable to its folder. Restart VS Code afterwards.
2. Install these VS Code extensions: **Extension Pack for Java**, **Community Server Connectors** and **XML** (Red Hat).
3. In the Explorer sidebar, open the **Servers** section. Right-click **Community Server Connector** → **Create New Server...** → **Yes** to download → **Apache Tomcat 10.1.x**.
4. Set Tomcat to port 8081: in Tomcat's `conf\server.xml` change the HTTP `<Connector port="8080"` to `8081`, then right-click Tomcat → **Edit Server** and set `"server.http.port"` to `"8081"`.

**Each run**

1. Build: `.\mvnw.cmd package`.
2. In **Servers**, right-click Tomcat → **Add Deployment** → File → `target\NFLRosterUpdater-1.0-SNAPSHOT.war`.
3. Right-click Tomcat → **Start Server**, then open <http://localhost:8081/NFLRosterUpdater-1.0-SNAPSHOT/>.

After changing code, build again and right-click Tomcat → **Publish Server (Full)**.

## Project structure

```
pom.xml, mvnw, mvnw.cmd, .mvn/      Maven build + wrapper
src/main/webapp/
  index.jsp                         redirects to the teams list
  teams.jsp, capReport.jsp, login.jsp   placeholder pages (mapped to /teams, /capReport, /login in web.xml)
  error_404.jsp, error_java.jsp     error pages
  styles.css
  includes/header.jsp, footer.jsp
  data/
    teams.xml        + teams.xsd
    players.xml      + players.xsd
    draftpicks.xml   + draftpicks.xsd
    league.xml       master document; its internal DTD links the three files above
  WEB-INF/web.xml
```

## Data

The seed league is the AFC North (BAL, CIN, CLE, PIT), with 6 prominent players per team. Each salary is around the player's real contract average per year.

| File | Holds | Namespace |
|---|---|---|
| `teams.xml` | city, name, conference, division | `team:` http://nflroster.example/teams |
| `players.xml` | player info, team, contract years, salary | `player:` http://nflroster.example/players |
| `draftpicks.xml` | season, round, original team, current owner | `pick:` http://nflroster.example/picks |

- **XSD:** each file has a schema that checks its values (salary above 0, contract 1–10 years, draft year 2026–2035, and so on).
- **DTD:** `league.xml` pulls in all three files as external entities, and its internal DTD checks with ID/IDREF that every player and pick points to a real team.
- **Salary cap:** set in `web.xml` (`salaryCap`). The demo value is $140M, so BAL and CIN start over the cap.

With the XML extension installed, VS Code checks each file against its XSD or DTD as you edit it and underlines any errors. For `league.xml`, also turn on the setting `"xml.validation.resolveExternalEntities": true`. Without it the extension doesn't read in the three data files and reports `league` as incomplete.

## Done

- Project setup, `web.xml`, header/footer includes, error pages, basic styles
- XML data, schemas and DTD

## To do

- Teams list and team pages
- League cap report (XSLT)
- Commissioner login with "remember me"
- Player actions: sign, waive, trade, update contract
- Draft pick trade/forfeit, team relocate/rebrand
- Final polish and testing
