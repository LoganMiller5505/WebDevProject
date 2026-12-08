<%@ page contentType="text/html;charset=UTF-8"
         import="java.io.File, java.math.BigDecimal, java.net.URLEncoder, java.nio.charset.StandardCharsets, java.nio.file.Files, java.nio.file.StandardCopyOption, java.util.*, javax.xml.XMLConstants, javax.xml.parsers.*, javax.xml.transform.*, javax.xml.transform.dom.DOMSource, javax.xml.transform.stream.StreamResult, javax.xml.validation.*, org.w3c.dom.*" %>
<%!
    // Field names are tried in order; each may be an attribute or a child element.
    private static final String[] TEAM_FIELDS  = {"team", "teamId", "teamRef", "teamID"};
    private static final String[] OWNER_FIELDS = {"currentOwner", "owner", "currentTeam", "ownerTeam"};
    private static final String[] ORIG_FIELDS  = {"originalTeam", "original", "originalOwner", "originTeam"};

    // ---------- XML read helpers ----------
    private static Document load(String path) throws Exception {
        DocumentBuilderFactory f = DocumentBuilderFactory.newInstance();
        f.setNamespaceAware(true);
        return f.newDocumentBuilder().parse(new File(path));
    }

    /** All elements with this local name, ignoring namespace prefix. */
    private static List<Element> all(Document d, String local) {
        NodeList nl = d.getElementsByTagNameNS("*", local);
        List<Element> out = new ArrayList<>();
        for (int i = 0; i < nl.getLength(); i++) out.add((Element) nl.item(i));
        return out;
    }

    /** First non-empty value found as an attribute or descendant element, trying each name in order. */
    private static String val(Element e, String... names) {
        for (String n : names) {
            if (e.hasAttribute(n) && !e.getAttribute(n).trim().isEmpty()) return e.getAttribute(n).trim();
            NodeList nl = e.getElementsByTagNameNS("*", n);
            if (nl.getLength() > 0) {
                String t = nl.item(0).getTextContent().trim();
                if (!t.isEmpty()) return t;
            }
        }
        return "";
    }

    private static String esc(String s) {
        if (s == null) return "";
        return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;");
    }

    /** Handles salaries stored as full dollars (52000000) or as millions (52.0). */
    private static double toDollars(String s) {
        try {
            double v = Double.parseDouble(s.replaceAll("[^0-9.]", ""));
            return v < 100000 ? v * 1_000_000 : v;
        } catch (Exception ex) { return 0; }
    }

    private static String money(double dollars) {
        return String.format("$%,.1fM", dollars / 1_000_000.0);
    }

    private static String teamKey(Element t)   { return val(t, "id", "abbr", "abbreviation", "code"); }
    private static String teamLabel(Element t) { return (val(t, "city") + " " + val(t, "name")).trim(); }

    private static String playerName(Element p) {
        String n = val(p, "name", "fullName");
        if (n.isEmpty()) n = (val(p, "firstName") + " " + val(p, "lastName")).trim();
        return n;
    }

    private static String pickLabel(Element k) {
        String orig = val(k, ORIG_FIELDS);
        return val(k, "season", "year") + " Round " + val(k, "round") + (orig.isEmpty() ? "" : " (orig. " + orig + ")");
    }

    // ---------- XML write helpers ----------
    /** Sets the first matching attribute/element. Returns false if none of the names exist. */
    private static boolean set(Element e, String value, String... names) {
        for (String n : names) {
            if (e.hasAttribute(n)) { e.setAttribute(n, value); return true; }
            NodeList nl = e.getElementsByTagNameNS("*", n);
            if (nl.getLength() > 0) { nl.item(0).setTextContent(value); return true; }
        }
        return false;
    }

    private static void put(Element e, String value, String... names) throws Exception {
        if (!set(e, value, names))
            throw new Exception("Could not find a '" + names[0] + "' field in the XML to update. "
                    + "Check the field names at the top of teams.jsp.");
    }

    private static void stripBlank(Node n) {
        NodeList kids = n.getChildNodes();
        for (int i = kids.getLength() - 1; i >= 0; i--) {
            Node c = kids.item(i);
            if (c.getNodeType() == Node.TEXT_NODE && c.getTextContent().trim().isEmpty()) n.removeChild(c);
            else stripBlank(c);
        }
    }

    /** Checks the in-memory document against its XSD. Nothing is written if this fails. */
    private static void validate(Document doc, String xsdPath, String label) throws Exception {
        stripBlank(doc.getDocumentElement());
        try {
            SchemaFactory.newInstance(XMLConstants.W3C_XML_SCHEMA_NS_URI)
                    .newSchema(new File(xsdPath)).newValidator().validate(new DOMSource(doc));
        } catch (org.xml.sax.SAXException ex) {
            throw new Exception(label + " would no longer match its schema, so nothing was changed: " + ex.getMessage());
        }
    }

    private static void write(Document doc, String xmlPath) throws Exception {
        doc.setXmlStandalone(true);
        Transformer t = TransformerFactory.newInstance().newTransformer();
        t.setOutputProperty(OutputKeys.INDENT, "yes");
        t.setOutputProperty(OutputKeys.ENCODING, "UTF-8");
        t.setOutputProperty("{http://xml.apache.org/xslt}indent-amount", "2");
        File tmp = new File(xmlPath + ".tmp");
        t.transform(new DOMSource(doc), new StreamResult(tmp));
        Files.move(tmp.toPath(), new File(xmlPath).toPath(), StandardCopyOption.REPLACE_EXISTING);
    }

    /** If players carry an id attribute, give the new player the next number in the same pattern. */
    private static void assignNewId(Element np, List<Element> players) {
        for (String attr : new String[]{"id", "playerId", "playerID"}) {
            if (!np.hasAttribute(attr)) continue;
            String old = np.getAttribute(attr);
            String prefix = old.replaceAll("\\d+$", "");
            int width = Math.max(1, old.length() - prefix.length());
            long max = 0;
            for (Element p : players) {
                String v = p.getAttribute(attr);
                if (v.startsWith(prefix) && v.substring(prefix.length()).matches("\\d{1,9}"))
                    max = Math.max(max, Long.parseLong(v.substring(prefix.length())));
            }
            np.setAttribute(attr, prefix + String.format("%0" + width + "d", max + 1));
            return;
        }
    }

    /** Turns checkbox values (list positions) into elements and confirms they belong to the expected team. */
    private static List<Element> resolve(List<Element> list, String[] idxs, String expectedTeam,
                                         String[] fields, String what) throws Exception {
        List<Element> out = new ArrayList<>();
        if (idxs == null) return out;
        for (String s : idxs) {
            int i;
            try { i = Integer.parseInt(s); }
            catch (NumberFormatException ex) { throw new Exception("Bad " + what + " selection."); }
            if (i < 0 || i >= list.size())
                throw new Exception("That " + what + " no longer exists. Reload the page and try again.");
            Element e = list.get(i);
            if (!val(e, fields).equals(expectedTeam))
                throw new Exception("A selected " + what + " doesn't belong to " + expectedTeam
                        + " any more. Reload the page and try again.");
            if (!out.contains(e)) out.add(e);
        }
        return out;
    }

    private static String trim(String s) { return s == null ? "" : s.trim(); }

    // ---------- the three actions: remove / add / trade ----------
    private static String applyAction(HttpServletRequest rq, String team, String dataDir) throws Exception {
        String action = rq.getParameter("action");
        if (action == null || team.isEmpty()) throw new Exception("Select a team first.");

        Map<String, String> labels = new LinkedHashMap<>();
        for (Element t : all(load(dataDir + "/teams.xml"), "team")) labels.put(teamKey(t), teamLabel(t));
        if (!labels.containsKey(team)) throw new Exception("Unknown team.");

        String playersXml = dataDir + "/players.xml", playersXsd = dataDir + "/players.xsd";
        String picksXml   = dataDir + "/draftpicks.xml", picksXsd = dataDir + "/draftpicks.xsd";

        // ---- remove a player ----
        if (action.equals("remove")) {
            Document pd = load(playersXml);
            List<Element> pl = all(pd, "player");
            Element p = resolve(pl, new String[]{rq.getParameter("playerIdx")}, team, TEAM_FIELDS, "player").get(0);
            String name = playerName(p);
            p.getParentNode().removeChild(p);
            validate(pd, playersXsd, "players.xml");
            write(pd, playersXml);
            return "Released " + name + " from " + labels.get(team) + ".";
        }

        // ---- add a player ----
        if (action.equals("add")) {
            String name = trim(rq.getParameter("name"));
            String pos = trim(rq.getParameter("position"));
            if (name.isEmpty() || pos.isEmpty()) throw new Exception("Player name and position are required.");
            int years;
            double salaryM;
            try {
                years = Integer.parseInt(trim(rq.getParameter("years")));
                salaryM = Double.parseDouble(trim(rq.getParameter("salary")));
            } catch (NumberFormatException ex) {
                throw new Exception("Contract years and salary must be numbers.");
            }
            if (years < 1 || years > 10) throw new Exception("Contract length must be 1 to 10 years.");
            if (salaryM <= 0) throw new Exception("Salary must be above 0.");

            Document pd = load(playersXml);
            List<Element> pl = all(pd, "player");
            if (pl.isEmpty()) throw new Exception("players.xml has no existing player to copy the structure from.");

            // Copy an existing player so the new one has the same structure, then overwrite the fields.
            Element tpl = pl.get(0);
            Element np = (Element) tpl.cloneNode(true);

            boolean inMillions = false;
            try {
                inMillions = Double.parseDouble(val(tpl, "salary").replaceAll("[^0-9.]", "")) < 100000;
            } catch (Exception ignore) { }
            String stored = inMillions
                    ? BigDecimal.valueOf(salaryM).stripTrailingZeros().toPlainString()
                    : String.valueOf(Math.round(salaryM * 1_000_000));

            if (!set(np, name, "name", "fullName")) {
                String[] parts = name.split("\\s+", 2);
                put(np, parts[0], "firstName");
                put(np, parts.length > 1 ? parts[1] : "", "lastName");
            }
            put(np, pos, "position", "pos");
            put(np, String.valueOf(years), "contractYears", "years", "contractLength");
            put(np, stored, "salary");
            put(np, team, TEAM_FIELDS);
            assignNewId(np, pl);

            tpl.getParentNode().appendChild(np);
            validate(pd, playersXsd, "players.xml");
            write(pd, playersXml);
            return "Added " + name + " to " + labels.get(team) + ".";
        }

        // ---- trade players and/or picks with another team ----
        if (action.equals("trade")) {
            String other = trim(rq.getParameter("otherTeam"));
            if (other.isEmpty() || other.equals(team) || !labels.containsKey(other))
                throw new Exception("Choose another team to trade with.");

            Document pd = load(playersXml), kd = load(picksXml);
            List<Element> pl = all(pd, "player"), kl = all(kd, "pick");

            List<Element> giveP = resolve(pl, rq.getParameterValues("giveP"), team,  TEAM_FIELDS,  "player");
            List<Element> getP  = resolve(pl, rq.getParameterValues("getP"),  other, TEAM_FIELDS,  "player");
            List<Element> giveK = resolve(kl, rq.getParameterValues("giveK"), team,  OWNER_FIELDS, "draft pick");
            List<Element> getK  = resolve(kl, rq.getParameterValues("getK"),  other, OWNER_FIELDS, "draft pick");

            if (giveP.size() + getP.size() + giveK.size() + getK.size() == 0)
                throw new Exception("Select at least one player or draft pick to trade.");

            List<String> sent = new ArrayList<>(), got = new ArrayList<>();
            for (Element p : giveP) { put(p, other, TEAM_FIELDS); sent.add(playerName(p)); }
            for (Element p : getP)  { put(p, team,  TEAM_FIELDS); got.add(playerName(p)); }
            for (Element k : giveK) { put(k, other, OWNER_FIELDS); sent.add(pickLabel(k)); }
            for (Element k : getK)  { put(k, team,  OWNER_FIELDS); got.add(pickLabel(k)); }

            boolean playersChanged = !giveP.isEmpty() || !getP.isEmpty();
            boolean picksChanged   = !giveK.isEmpty() || !getK.isEmpty();
            // Validate everything first so a failure can't leave one file changed and the other not.
            if (playersChanged) validate(pd, playersXsd, "players.xml");
            if (picksChanged)   validate(kd, picksXsd, "draftpicks.xml");
            if (playersChanged) write(pd, playersXml);
            if (picksChanged)   write(kd, picksXml);

            return "Trade with " + labels.get(other) + " complete. Sent: "
                    + (sent.isEmpty() ? "nothing" : String.join(", ", sent)) + ". Received: "
                    + (got.isEmpty() ? "nothing" : String.join(", ", got)) + ".";
        }

        throw new Exception("Unknown action.");
    }
%>
<%
    request.setCharacterEncoding("UTF-8");
    String selected = request.getParameter("team");
    if (selected == null) selected = "";
    String dataDir = application.getRealPath("/data");
    String flash = request.getParameter("msg");
    String error = null;
    boolean actionFailed = false;

    // ----- handle a submitted action (POST), then redirect so a refresh can't repeat it -----
    // Only the logged-in commissioner can add, drop or trade.
    boolean loggedIn = session.getAttribute("commissioner") != null;
    if ("POST".equalsIgnoreCase(request.getMethod())) {
        if (!loggedIn) {
            response.sendRedirect(request.getContextPath() + "/login?next="
                    + URLEncoder.encode("teams?team=" + selected, StandardCharsets.UTF_8));
            return;
        }
        try {
            String result;
            synchronized (application) {
                result = applyAction(request, selected, dataDir);
            }
            response.sendRedirect(request.getContextPath() + "/teams?team="
                    + URLEncoder.encode(selected, StandardCharsets.UTF_8)
                    + "&msg=" + URLEncoder.encode(result, StandardCharsets.UTF_8));
            return;
        } catch (Exception ex) {
            error = ex.getMessage() != null ? ex.getMessage() : ex.toString();
            actionFailed = true;
        }
    }

    // After a failed action, reopen the panel the user was working in.
    String failedMode = "";
    if (actionFailed) failedMode = "trade".equals(request.getParameter("action")) ? "trade" : "roster";

    // ----- load data for display -----
    List<Element> teams = new ArrayList<>();
    List<Element> allPlayers = new ArrayList<>();
    List<Element> allPicks = new ArrayList<>();
    Map<String, String> teamNames = new LinkedHashMap<>();
    Map<String, List<Integer>> playersByTeam = new HashMap<>();
    Map<String, List<Integer>> picksByTeam = new HashMap<>();
    Element selectedTeam = null;
    String loadError = null;

    try {
        teams = all(load(dataDir + "/teams.xml"), "team");
        for (Element t : teams) {
            teamNames.put(teamKey(t), teamLabel(t));
            if (teamKey(t).equals(selected)) selectedTeam = t;
        }
        allPlayers = all(load(dataDir + "/players.xml"), "player");
        allPicks = all(load(dataDir + "/draftpicks.xml"), "pick");

        for (int i = 0; i < allPlayers.size(); i++) {
            String owner = val(allPlayers.get(i), TEAM_FIELDS);
            if (!playersByTeam.containsKey(owner)) playersByTeam.put(owner, new ArrayList<Integer>());
            playersByTeam.get(owner).add(i);
        }
        for (int i = 0; i < allPicks.size(); i++) {
            String owner = val(allPicks.get(i), OWNER_FIELDS);
            if (!picksByTeam.containsKey(owner)) picksByTeam.put(owner, new ArrayList<Integer>());
            picksByTeam.get(owner).add(i);
        }
    } catch (Exception ex) {
        loadError = ex.getClass().getSimpleName() + ": " + ex.getMessage();
    }

    List<Integer> myPlayers = playersByTeam.containsKey(selected) ? playersByTeam.get(selected) : new ArrayList<Integer>();
    List<Integer> myPicks = picksByTeam.containsKey(selected) ? picksByTeam.get(selected) : new ArrayList<Integer>();

    double payroll = 0;
    for (Integer i : myPlayers) payroll += toDollars(val(allPlayers.get(i), "salary"));

    double cap = 0;
    String capParam = application.getInitParameter("salaryCap");
    if (capParam != null) cap = toDollars(capParam);
%>
<!DOCTYPE html>
<html>
<head>
    <meta charset="UTF-8">
    <title>NFL Roster Updater - Teams</title>
    <link rel="stylesheet" href="styles.css">
    <style>
        .success { color: #1b7f3b; font-weight: bold; }
        .error   { color: #b00020; font-weight: bold; }
        .manage-cell  { display: none; }
        .manage-panel { display: none; border: 1px solid #999; padding: 0 16px 16px; margin: 16px 0; }
        .mode-roster .manage-cell  { display: table-cell; }
        .mode-roster .panel-roster { display: block; }
        .mode-trade  .panel-trade  { display: block; }
        .trade-cols { display: flex; gap: 16px; flex-wrap: wrap; margin: 12px 0; }
        .trade-cols fieldset { min-width: 260px; }
        .manage-panel label.field { display: inline-block; margin: 4px 12px 4px 0; }
    </style>
</head>
<body>
<%@ include file="includes/header.jsp" %>

<h1>Teams</h1>

<% if (flash != null && !flash.isEmpty()) { %>
    <p class="success"><%= esc(flash) %></p>
<% } %>
<% if (error != null) { %>
    <p class="error"><%= esc(error) %></p>
<% } %>
<% if (loadError != null) { %>
    <p class="error">Could not read the XML data: <%= esc(loadError) %></p>
<% } %>

<form method="get" action="teams">
    <label for="team">Select a team:</label>
    <select name="team" id="team" onchange="this.form.submit()">
        <option value="">-- Select a team --</option>
        <% for (Element t : teams) { %>
            <option value="<%= esc(teamKey(t)) %>" <%= teamKey(t).equals(selected) ? "selected" : "" %>>
                <%= esc(teamLabel(t)) %>
            </option>
        <% } %>
    </select>
    <noscript><button type="submit">View</button></noscript>
</form>

<% if (selectedTeam != null) { %>

<div id="teamView" data-mode="<%= failedMode %>" class="<%= failedMode.isEmpty() ? "" : "mode-" + failedMode %>">

    <h2>
        <img class="team-logo" src="images/logos/<%= esc(selected) %>.png" alt=""
            onerror="this.style.display='none'">
        <%= esc(teamLabel(selectedTeam)) %>
    </h2>
    <p><%= esc(val(selectedTeam, "conference")) %> &ndash; <%= esc(val(selectedTeam, "division")) %></p>

    <% if (loggedIn) { %>
        <p>
            <button type="button" onclick="setMode('roster')">Drop / Add players</button>
            <button type="button" onclick="setMode('trade')">Trade</button>
        </p>
    <% } else { %>
        <p><em><a href="<%= response.encodeURL("login?next=teams?team=" + esc(selected)) %>">Log in</a>
            to add, drop, or trade players.</em></p>
    <% } %>

    <!-- ===== Drop / Add panel (hidden until its button is clicked) ===== -->
    <div class="manage-panel panel-roster">
        <p><em>To drop a player, use the Release button in the roster table below.</em></p>

        <h3>Add a player to <%= esc(teamLabel(selectedTeam)) %></h3>
        <form method="post" action="teams">
            <input type="hidden" name="action" value="add">
            <input type="hidden" name="team" value="<%= esc(selected) %>">
            <label class="field">Name <input type="text" name="name" required></label>
            <label class="field">Position <input type="text" name="position" size="4" required></label>
            <label class="field">Contract years
                <input type="number" name="years" min="1" max="10" required style="width:5em"></label>
            <label class="field">Salary ($M per year)
                <input type="number" name="salary" min="0.1" step="0.1" required style="width:7em"></label>
            <button type="submit">Add player</button>
        </form>

    </div>

    <!-- ===== Trade panel (hidden until its button is clicked) ===== -->
    <div class="manage-panel panel-trade">
        <h3>Trade with another team</h3>
        <form method="post" action="teams" id="tradeForm">
            <input type="hidden" name="action" value="trade">
            <input type="hidden" name="team" value="<%= esc(selected) %>">

            <label for="otherTeam">Trade partner:</label>
            <select name="otherTeam" id="otherTeam" onchange="showPartner()" required>
                <option value="">-- Select a team --</option>
                <% for (Element t : teams) { if (teamKey(t).equals(selected)) continue; %>
                    <option value="<%= esc(teamKey(t)) %>"><%= esc(teamLabel(t)) %></option>
                <% } %>
            </select>

            <div class="trade-cols">
                <fieldset>
                    <legend>You send (<%= esc(teamLabel(selectedTeam)) %>)</legend>
                    <strong>Players</strong><br>
                    <% if (myPlayers.isEmpty()) { %><em>none</em><br><% } %>
                    <% for (Integer i : myPlayers) { Element p = allPlayers.get(i); %>
                        <label><input type="checkbox" name="giveP" value="<%= i %>">
                            <%= esc(playerName(p)) %> (<%= esc(val(p, "position", "pos")) %>)</label><br>
                    <% } %>
                    <strong>Draft picks</strong><br>
                    <% if (myPicks.isEmpty()) { %><em>none</em><br><% } %>
                    <% for (Integer i : myPicks) { Element k = allPicks.get(i); %>
                        <label><input type="checkbox" name="giveK" value="<%= i %>">
                            <%= esc(pickLabel(k)) %></label><br>
                    <% } %>
                </fieldset>

                <% for (Element t : teams) {
                       String tk = teamKey(t);
                       if (tk.equals(selected)) continue;
                       List<Integer> theirPlayers = playersByTeam.containsKey(tk) ? playersByTeam.get(tk) : new ArrayList<Integer>();
                       List<Integer> theirPicks = picksByTeam.containsKey(tk) ? picksByTeam.get(tk) : new ArrayList<Integer>();
                %>
                <fieldset class="partner" data-team="<%= esc(tk) %>" style="display:none">
                    <legend>You receive (<%= esc(teamLabel(t)) %>)</legend>
                    <strong>Players</strong><br>
                    <% if (theirPlayers.isEmpty()) { %><em>none</em><br><% } %>
                    <% for (Integer i : theirPlayers) { Element p = allPlayers.get(i); %>
                        <label><input type="checkbox" name="getP" value="<%= i %>" disabled>
                            <%= esc(playerName(p)) %> (<%= esc(val(p, "position", "pos")) %>)</label><br>
                    <% } %>
                    <strong>Draft picks</strong><br>
                    <% if (theirPicks.isEmpty()) { %><em>none</em><br><% } %>
                    <% for (Integer i : theirPicks) { Element k = allPicks.get(i); %>
                        <label><input type="checkbox" name="getK" value="<%= i %>" disabled>
                            <%= esc(pickLabel(k)) %></label><br>
                    <% } %>
                </fieldset>
                <% } %>
            </div>

            <button type="submit" onclick="return confirm('Execute this trade?');">Execute trade</button>
        </form>
    </div>

    <!-- ===== Roster ===== -->
    <h3>Roster (<%= myPlayers.size() %>)</h3>
    <% if (myPlayers.isEmpty()) { %>
        <p>No players found for this team.</p>
    <% } else { %>
        <table border="1" cellpadding="6" cellspacing="0">
            <tr>
                <th>Player</th><th>Position</th><th>Contract (years)</th><th>Salary</th>
                <th class="manage-cell">Action</th>
            </tr>
            <% for (Integer i : myPlayers) { Element p = allPlayers.get(i); %>
            <tr>
                <td><%= esc(playerName(p)) %></td>
                <td><%= esc(val(p, "position", "pos")) %></td>
                <td><%= esc(val(p, "contractYears", "years", "contractLength")) %></td>
                <td><%= money(toDollars(val(p, "salary"))) %></td>
                <td class="manage-cell">
                    <form method="post" action="teams" style="margin:0"
                          onsubmit="return confirm('Release this player from the roster?');">
                        <input type="hidden" name="action" value="remove">
                        <input type="hidden" name="team" value="<%= esc(selected) %>">
                        <input type="hidden" name="playerIdx" value="<%= i %>">
                        <button type="submit">Release</button>
                    </form>
                </td>
            </tr>
            <% } %>
            <tr>
                <td colspan="3"><strong>Total payroll</strong></td>
                <td><strong><%= money(payroll) %></strong></td>
                <td class="manage-cell"></td>
            </tr>
        </table>
        <% if (cap > 0) { %>
            <p>
                Salary cap: <%= money(cap) %> &ndash;
                <% if (payroll > cap) { %>
                    <strong style="color:#b00020;">OVER the cap by <%= money(payroll - cap) %></strong>
                <% } else { %>
                    <strong style="color:#1b7f3b;"><%= money(cap - payroll) %> under the cap</strong>
                <% } %>
            </p>
        <% } %>
    <% } %>

    <!-- ===== Draft picks ===== -->
    <h3>Draft picks (<%= myPicks.size() %>)</h3>
    <% if (myPicks.isEmpty()) { %>
        <p>This team owns no draft picks.</p>
    <% } else { %>
        <table border="1" cellpadding="6" cellspacing="0">
            <tr><th>Season</th><th>Round</th><th>Original team</th></tr>
            <% for (Integer i : myPicks) {
                   Element k = allPicks.get(i);
                   String orig = val(k, ORIG_FIELDS);
                   String origLabel = teamNames.containsKey(orig) ? teamNames.get(orig) : orig;
            %>
            <tr>
                <td><%= esc(val(k, "season", "year")) %></td>
                <td><%= esc(val(k, "round")) %></td>
                <td><%= esc(origLabel) %><%= orig.equals(selected) ? "" : " (acquired)" %></td>
            </tr>
            <% } %>
        </table>
    <% } %>

</div>

<% } else if (loadError == null) { %>
    <p>Choose a team from the dropdown to see its roster and draft picks.</p>
<% } %>

<script>
    // Clicking a button opens its panel; clicking the same button again closes it.
    function setMode(mode) {
        var v = document.getElementById('teamView');
        var next = (v.getAttribute('data-mode') === mode) ? '' : mode;
        v.setAttribute('data-mode', next);
        v.className = next ? 'mode-' + next : '';
    }
    // Show only the chosen partner's players/picks; disable and clear the rest so they aren't submitted.
    function showPartner() {
        var v = document.getElementById('otherTeam').value;
        document.querySelectorAll('#tradeForm fieldset.partner').forEach(function (fs) {
            var match = fs.getAttribute('data-team') === v;
            fs.style.display = match ? 'block' : 'none';
            fs.querySelectorAll('input').forEach(function (inp) {
                inp.disabled = !match;
                if (!match) inp.checked = false;
            });
        });
    }
</script>

<jsp:include page="includes/footer.jsp" />
</body>
</html>
