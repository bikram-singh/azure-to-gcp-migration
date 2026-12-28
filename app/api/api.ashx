<%@ WebHandler Language="C#" Class="OrdersApi" %>
using System;
using System.Collections.Generic;
using System.Configuration;
using System.Data.Odbc;
using System.IO;
using System.Web;
using System.Web.Script.Serialization;

// App tier. One small handler, no NuGet packages: IIS compiles it on first use.
//   GET  api.ashx?op=status   where the app and the database are running
//   GET  api.ashx?op=orders   newest 10 orders
//   GET  api.ashx?op=products product list
//   POST api.ashx?op=orders   customer, product_id, quantity
public class OrdersApi : IHttpHandler
{
    public bool IsReusable { get { return true; } }

    public void ProcessRequest(HttpContext ctx)
    {
        ctx.Response.ContentType = "application/json";
        ctx.Response.Cache.SetCacheability(HttpCacheability.NoCache);
        ctx.Response.TrySkipIisCustomErrors = true;
        object result;
        try
        {
            string op = ctx.Request.QueryString["op"] ?? "status";
            bool post = ctx.Request.HttpMethod == "POST";
            if (op == "orders" && post) result = AddOrder(ctx);
            else if (post) { ctx.Response.StatusCode = 405; result = Error("Method not allowed"); }
            else if (op == "orders") result = Query(
                "SELECT o.order_id, o.customer, p.name AS product, o.quantity, o.served_by, " +
                "to_char(o.created_at AT TIME ZONE 'Asia/Kolkata', 'DD Mon HH24:MI') AS created " +
                "FROM orders o JOIN products p USING (product_id) ORDER BY o.order_id DESC LIMIT 10");
            else if (op == "products") result = Query(
                "SELECT product_id, name, description, image, price_inr::text AS price_inr FROM products ORDER BY product_id");
            else if (op == "status") result = Status();
            else { ctx.Response.StatusCode = 404; result = Error("Unknown operation"); }
        }
        catch (ArgumentException ex)
        {
            ctx.Response.StatusCode = 400;
            result = Error(ex.Message);
        }
        catch (Exception ex)
        {
            // Details go to the server log only. The caller gets a generic message.
            System.Diagnostics.Trace.TraceError(ex.ToString());
            LogError(ex);
            ctx.Response.StatusCode = 503;
            result = Error("The app tier cannot reach the database");
        }
        ctx.Response.Write(new JavaScriptSerializer().Serialize(result));
    }

    static object Error(string message)
    {
        return new Dictionary<string, object> { { "error", message } };
    }

    static void LogError(Exception ex)
    {
        try
        {
            string dir = ConfigurationManager.AppSettings["LogDir"];
            if (!string.IsNullOrEmpty(dir))
                File.AppendAllText(Path.Combine(dir, "api-errors.log"),
                    DateTime.UtcNow.ToString("s") + "Z " + ex.Message + Environment.NewLine);
        }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }

    static OdbcConnection Open()
    {
        var c = new OdbcConnection(ConfigurationManager.ConnectionStrings["Orders"].ConnectionString);
        c.Open();
        return c;
    }

    static List<Dictionary<string, object>> Query(string sql)
    {
        var rows = new List<Dictionary<string, object>>();
        using (var c = Open())
        using (var cmd = new OdbcCommand(sql, c))
        using (var r = cmd.ExecuteReader())
            while (r.Read())
            {
                var row = new Dictionary<string, object>();
                for (int i = 0; i < r.FieldCount; i++) row[r.GetName(i)] = r.IsDBNull(i) ? null : r.GetValue(i);
                rows.Add(row);
            }
        return rows;
    }

    static object Status()
    {
        var s = Query(
            "SELECT current_setting('server_version') AS db_version, " +
            "CASE WHEN EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'azure_pg_admin') THEN 'Azure (PostgreSQL)' " +
            "WHEN EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'cloudsqlsuperuser') THEN 'Google Cloud (Cloud SQL)' " +
            "ELSE 'Other' END AS db_cloud, " +
            "(SELECT count(*) FROM orders)::int AS orders, " +
            "(SELECT coalesce(max(order_id), 0) FROM orders)::int AS last_order")[0];
        s["app_host"] = Environment.MachineName;
        s["app_cloud"] = Cloud();
        s["app_os"] = "Windows Server (IIS)";
        return s;
    }

    static object AddOrder(HttpContext ctx)
    {
        // Unvalidated is safe here: SQL uses parameters, and the page writes values as plain text.
        var form = ctx.Request.Unvalidated.Form;
        string customer = (form["customer"] ?? "").Trim();
        int product, quantity;
        if (customer.Length < 1 || customer.Length > 60) throw new ArgumentException("Customer must be 1 to 60 characters");
        if (!int.TryParse(form["product_id"], out product)) throw new ArgumentException("Choose a product");
        if (!int.TryParse(form["quantity"], out quantity) || quantity < 1 || quantity > 100)
            throw new ArgumentException("Quantity must be 1 to 100");
        using (var c = Open())
        {
            using (var check = new OdbcCommand("SELECT count(*)::int FROM products WHERE product_id = ?", c))
            {
                check.Parameters.AddWithValue("p", product);
                if (Convert.ToInt32(check.ExecuteScalar()) == 0) throw new ArgumentException("Choose a product");
            }
            using (var cmd = new OdbcCommand(
                "INSERT INTO orders (customer, product_id, quantity, served_by) VALUES (?, ?, ?, ?) RETURNING order_id::int", c))
            {
                cmd.Parameters.AddWithValue("c", customer);
                cmd.Parameters.AddWithValue("p", product);
                cmd.Parameters.AddWithValue("q", quantity);
                cmd.Parameters.AddWithValue("s", Cloud());
                return new Dictionary<string, object> { { "order_id", Convert.ToInt32(cmd.ExecuteScalar()) } };
            }
        }
    }

    // The hardware vendor in the BIOS says which cloud this VM runs on, so the page
    // changes from Azure to Google Cloud after the migration with no code change.
    static string Cloud()
    {
        string v = null;
        try
        {
            v = Microsoft.Win32.Registry.GetValue(
                @"HKEY_LOCAL_MACHINE\HARDWARE\DESCRIPTION\System\BIOS", "SystemManufacturer", null) as string;
        }
        catch (Exception) { }
        if (v == null) return "Unknown";
        if (v.IndexOf("Microsoft", StringComparison.OrdinalIgnoreCase) >= 0) return "Azure";
        if (v.IndexOf("Google", StringComparison.OrdinalIgnoreCase) >= 0) return "Google Cloud";
        return v;
    }
}
