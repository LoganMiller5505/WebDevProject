<%@ page contentType="text/html;charset=UTF-8" import="java.io.File, java.util.*, javax.xml.parsers.*, org.w3c.dom.*" %>
<%!
    // Same field-name guesses as teams.jsp; each may be an attribute or a child element.
    private static final String[] TEAM_FIELDS = {"team", "teamId", "teamRef", "teamID"};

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
%>
<%
    String dataDir = application.getRealPath("/data");
    String error = null;

    List<Element> teams = new ArrayList<>();
    final Map<String, Double> payroll = new HashMap<>();
    Map<String, Integer> rosterSize = new HashMap<>();

    try {
        teams = all(load(dataDir + "/teams.xml"), "team");
        for (Element p : all(load(dataDir + "/players.xml"), "player")) {
            String tk = val(p, TEAM_FIELDS);
            double pay = toDollars(val(p, "salary"));
            payroll.put(tk, (payroll.containsKey(tk) ? payroll.get(tk) : 0.0) + pay);
            rosterSize.put(tk, (rosterSize.containsKey(tk) ? rosterSize.get(tk) : 0) + 1);
        }
    } catch (Exception ex) {
        error = ex.getClass().getSimpleName() + ": " + ex.getMessage();
    }

    // Highest payroll first
    Collections.sort(teams, new Comparator<Element>() {
        public int compare(Element a, Element b) {
            double pa = payroll.containsKey(teamKey(a)) ? payroll.get(teamKey(a)) : 0.0;
            double pb = payroll.containsKey(teamKey(b)) ? payroll.get(teamKey(b)) : 0.0;
            return Double.compare(pb, pa);
        }
    });

    double cap = 0;
    String capParam = application.getInitParameter("salaryCap");
    if (capParam != null) cap = toDollars(capParam);

    int overCount = 0, underCount = 0;
    double leagueTotal = 0;
    for (Element t : teams) {
        double pay = payroll.containsKey(teamKey(t)) ? payroll.get(teamKey(t)) : 0.0;
        leagueTotal += pay;
        if (cap > 0) { if (pay > cap) overCount++; else underCount++; }
    }
%>
<!DOCTYPE html>
<html>
<head>
    <meta charset="UTF-8">
    <title>NFL Roster Updater - Salary Cap Report</title>
    <link rel="stylesheet" href="styles.css">
    <style>
        .over  { color: #b00020; font-weight: bold; }
        .under { color: #1b7f3b; font-weight: bold; }
        td.num, th.num { text-align: right; }
        tr.over-row { background: #fdecee; }
    </style>
</head>
<body>
<%@ include file="includes/header.jsp" %>

<h1>Salary Cap Report</h1>

<% if (error != null) { %>
    <p class="over">Could not read the XML data: <%= esc(error) %></p>
<% } else if (cap <= 0) { %>
    <p class="over">No <code>salaryCap</code> value was found in web.xml, so over/under status can't be shown.</p>
<% } %>

<% if (error == null) { %>

    <% if (cap > 0) { %>
    <p>
        Salary cap: <strong><%= money(cap) %></strong> per team &ndash;
        <span class="over"><%= overCount %> over</span>,
        <span class="under"><%= underCount %> under</span>
    </p>
    <% } %>

    <table border="1" cellpadding="6" cellspacing="0">
        <tr>
            <th>Team</th>
            <th>Conference / Division</th>
            <th class="num">Players</th>
            <th class="num">Total payroll</th>
            <% if (cap > 0) { %>
                <th class="num">Cap space</th>
                <th>Status</th>
            <% } %>
        </tr>
        <% for (Element t : teams) {
               String tk = teamKey(t);
               double pay = payroll.containsKey(tk) ? payroll.get(tk) : 0.0;
               int count = rosterSize.containsKey(tk) ? rosterSize.get(tk) : 0;
               boolean over = cap > 0 && pay > cap;
        %>
        <tr class="<%= over ? "over-row" : "" %>">
            <td>
                <img class="team-logo" src="images/logos/<%= esc(tk) %>.png" alt=""
                    onerror="this.style.display='none'">
                <a href="teams?team=<%= esc(tk) %>"><%= esc(teamLabel(t)) %></a>
            </td>
            <td><%= esc(val(t, "conference")) %> &ndash; <%= esc(val(t, "division")) %></td>
            <td class="num"><%= count %></td>
            <td class="num"><%= money(pay) %></td>
            <% if (cap > 0) { %>
                <td class="num <%= over ? "over" : "under" %>">
                    <%= over ? "-" + money(pay - cap) : money(cap - pay) %>
                </td>
                <td class="<%= over ? "over" : "under" %>">
                    <%= over ? "OVER the cap" : "Under the cap" %>
                </td>
            <% } %>
        </tr>
        <% } %>
        <tr>
            <td colspan="3"><strong>League total</strong></td>
            <td class="num"><strong><%= money(leagueTotal) %></strong></td>
            <% if (cap > 0) { %><td></td><td></td><% } %>
        </tr>
    </table>

    <p><small>Teams are sorted by payroll, highest first. Click a team to view or edit its roster.</small></p>

<% } %>

<jsp:include page="includes/footer.jsp" />
</body>
</html>
