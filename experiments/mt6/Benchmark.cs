#!/usr/bin/env dotnet
#:property TargetFramework=net10.0
#:property PublishAot=false
#:property Nullable=enable
#:property TreatWarningsAsErrors=true
// Use the existing Ninja graphs and testbenches. Each directory has its own
// firmware, simulator, coverage and verbose CTest output. No Git edits.
using System.Diagnostics;
using System.Globalization;
using System.Text.RegularExpressions;

CultureInfo.CurrentCulture = CultureInfo.InvariantCulture;
try
{
    return Compare(args);
}
catch (Exception error) when (error is IOException or UnauthorizedAccessException or
    InvalidOperationException or InvalidDataException or FormatException or OverflowException or
    System.ComponentModel.Win32Exception)
{
    Console.Error.WriteLine($"Comparison failed. {error.Message}");
    return 1;
}

static int Compare(string[] args)
{
    bool report = args.Length == 2 && args[0] == "--report";
    if (!(report ? Directory.Exists(args[1]) : args.Length==3 && args.All(Directory.Exists)))
    {
        Console.Error.WriteLine("Expected existing directories RISCUE_ROOT NEXRT_ROOT OUTPUT or --report OUTPUT");
        return 2;
    }
    var cpu = report ? "" : Path.GetFullPath(args[0]);
    var os = report ? "" : Path.GetFullPath(args[1]);
    var output = Path.GetFullPath(args[^1]);
    if (!report && (!File.Exists(Path.Combine(cpu, "experiments/mt6/snapshot.svh")) ||
        !File.Exists(Path.Combine(os, "examples/mt2.cpp"))))
        throw new IOException("Missing paired MT6.7 checkouts.");
    string[] designs = ["RAM", "MT2", "MT6", "MT6.1", "MT6.2", "MT6.3", "MT6.4", "MT6.5", "MT6.6", "MT6.7"];
    string[] seeds = ["27", "414", "1057"];
    var rows = new List<string>();
    var histogram = new List<string> { "workload,design,ack_cycles,frequency" };
    foreach (bool busy in new[] { false, true })
    {
        var work = busy ? "busy" : "paced";
        double baseline = 0;
        foreach (var design in designs)
        {
            bool software = design is "RAM" or "MT2";
            var build = Path.Combine(output, $"{work}-{(software ? "software" : design)}");
            var prefix = design switch { "RAM" => "ram", "MT2" => "normal", _ => "mt3_normal" };
            var log = build + ".txt";
            if (!report && design != "MT2")
            {
                Directory.CreateDirectory(build);
                var config = new List<string> { "-S", os, "-B", build, "-G", "Ninja",
                    "-DRTOS_TARGET_ID=riscue-" + (software ? "mt2" : "mt6"),
                    "-DRISCUE_ROOT=" + cpu, "-DBANKS=4", "-DMT_BENCH_BUSY=" + (busy ? "ON" : "OFF"),
                    "-D" + (software ? "MT2" : "MT3") + "_SEEDS=" + string.Join(';', seeds) };
                if (!software) config.Add("-DMT61_DIRECT=" + (design == "MT6" ? "OFF" : "ON"));
                if (!software) config.Add("-DMT62=" + (design is "MT6.2" or "MT6.3" or "MT6.4" or "MT6.5" or "MT6.6" or "MT6.7" ? "ON" : "OFF"));
                if (!software) config.Add("-DMT63=" + (design is "MT6.3" or "MT6.4" or "MT6.5" or "MT6.6" or "MT6.7" ? "ON" : "OFF"));
                if (!software) config.Add("-DMT64=" + (design is "MT6.4" or "MT6.5" or "MT6.6" or "MT6.7" ? "ON" : "OFF"));
                if (!software) config.Add("-DMT65=" + (design is "MT6.5" or "MT6.6" or "MT6.7" ? "ON" : "OFF"));
                if (!software) config.Add("-DMT66=" + (design is "MT6.6" or "MT6.7" ? "ON" : "OFF"));
                if (!software) config.Add("-DMT67=" + (design == "MT6.7" ? "ON" : "OFF"));
                Run("cmake", config);
                bool paired = design is "MT6.2" or "MT6.3" or "MT6.4" or "MT6.5" or "MT6.6" or "MT6.7";
                var targets = new List<string> { "--build", build, "-j", "3", "--target",
                    software ? "ram" : "mt3" };
                if (software) targets.Add("mt2");
                else if (!busy)
                {
                    targets.Add("full_stress");
                    if (paired) targets.Add("full_stress_measured");
                }
                Run("cmake", targets);
                string filter = software ? "^(ram|normal)_" :
                    busy ? "^mt3_normal_" : paired ? "^(mt3_normal_|full_stress_(measured_)?normal_)" :
                    "^(mt3_normal_|full_stress_normal_)";
                Run("ctest", ["--test-dir", build, "-j", "3", "-V", "--no-tests=error", "-R", filter, "-O", log]);
            }
            var lines = File.ReadAllLines(log);
            var samples = new List<Sample>();
            var latencies = new List<int>();
            foreach (var seed in seeds)
            {
                var name = $"{prefix}_{seed}";
                var record = Record(lines, name);
                var sample = Parse(record, design, busy);
                var times = record.Where(s => s.Contains("ACK_SAMPLE ", StringComparison.Ordinal))
                    .Select(s => Field(s, "cycles")).ToArray();
                if (times.Length != 24 || times.Min() <= 0 || times.Max() != sample.Peak ||
                    times.Sum() != sample.Ack)
                    throw new InvalidDataException($"Inconsistent IRQ samples for {design} {name}");
                latencies.AddRange(times);
                samples.Add(sample);
            }
            double cycles = samples.Average(s => s.Cycles);
            // Pool identical seed sets. Nearest rank selects an observed cycle
            // count, including when p99 equals the maximum for 72 observations.
            latencies.Sort();
            int Percentile(int p) => latencies[(p * latencies.Count + 99) / 100 - 1];
            foreach (var bin in latencies.GroupBy(t => t))
                histogram.Add($"{work},{design},{bin.Key},{bin.Count()}");
            if (design == "RAM") baseline = cycles;
            var interval = samples.Sum(s => s.DirectCount) == 0 ? "" :
                ((double)samples.Sum(s => s.DirectCycles) / samples.Sum(s => s.DirectCount)).ToString("F2");
            // The checked semaphore experiment has a separate workload and denominator.
            string handoff = "";
            string measured = "";
            if (!software && !busy)
            {
                string MeanHandoff(string profile)
                {
                    var grants = seeds.Select(seed =>
                    {
                        var run = Record(lines, profile + "_normal_" + seed);
                        VerifyFirmware(run, design);
                        var entry = run.Single(s => s.Contains("HANDOFF count=64 ", StringComparison.Ordinal));
                        int sum = Field(entry, "sum"), peak = Field(entry, "max");
                        if (peak <= 0 || sum < peak + 63L || sum > peak * 64L)
                            throw new InvalidDataException($"Invalid grant latency for {design} {profile}");
                        return sum;
                    });
                    return (grants.Sum() / (64.0 * seeds.Length)).ToString("F2");
                }
                handoff = MeanHandoff("full_stress");
                if (design is "MT6.2" or "MT6.3" or "MT6.4" or "MT6.5" or "MT6.6" or "MT6.7") measured = MeanHandoff("full_stress_measured");
            }
            rows.Add($"{work},{design},{cycles:F2},{(busy ? 512 : 128)*1e6/cycles:F2},{baseline/cycles:F3}," +
                $"{samples.Sum(s=>s.Ack)/72.0:F2},{samples.Max(s=>s.Peak)},{samples.Sum(s=>s.DirectCount)},{interval},{handoff},{Percentile(50)},{Percentile(95)},{Percentile(99)},{measured}");
        }
    }
    rows.Insert(0,"workload,design,cycles,iterations_per_million_cycles,speedup,ack_mean,ack_peak,direct_yields,direct_mean,stress_grant_to_app,ack_p50,ack_p95,ack_p99,measured_grant_to_app");
    // Keep a previous complete result intact if validation or a write fails.
    var summary = Path.Combine(output, "summary.csv");
    var scratch = summary + "." + Guid.NewGuid().ToString("N");
    File.WriteAllLines(scratch, rows);
    var bins = Path.Combine(output, "histogram.csv");
    File.WriteAllLines(scratch + ".bins", histogram);
    File.Move(scratch + ".bins", bins, true);
    File.Move(scratch, summary, true);
    foreach (var line in rows) Console.WriteLine(line);
    return 0;
}

// Pass arguments without a shell. Build and test failures invalidate the run.
static void Run(string tool, IEnumerable<string> arguments)
{
    var start = new ProcessStartInfo(tool) { UseShellExecute = false };
    foreach (var arg in arguments) start.ArgumentList.Add(arg);
    using var proc = Process.Start(start) ?? throw new IOException(tool);
    proc.WaitForExit();
    if (proc.ExitCode != 0) throw new InvalidOperationException($"{tool} exited {proc.ExitCode}");
}

// Require one complete record from the intended route. RAM always has
// ordinary interrupt delivery despite its zero fast-vector control flag.
static string[] Record(string[] lines, string name)
{
    // CTest -O can wrap the verdict onto the next line even when the
    // corresponding stdout line is unwrapped.
    var completed = Regex.Matches(string.Join('\n', lines), $@"Test\s+#(\d+):\s+{name}\s+\.+\s+Passed\b").Single();
    return lines.Where(line => line.TrimStart().StartsWith(completed.Groups[1].Value + ": ",
        StringComparison.Ordinal)).ToArray();
}

static int Field(string s, string name) =>
    int.Parse(Regex.Match(s, $@"\b{name}=(\d+)\b").Groups[1].Value, CultureInfo.InvariantCulture);

static void VerifyFirmware(string[] lines, string design)
{
    // MT6.4 and later also require the MT6.3 firmware path.
    var invocation = lines.Single(s => s.Contains("Test command: ", StringComparison.Ordinal));
    if (invocation.Contains("\"+picker66\"", StringComparison.Ordinal))
        throw new InvalidDataException("Checked busy image cannot supply benchmark samples.");
    if ((design is "MT6.3" or "MT6.4" or "MT6.5" or "MT6.6" or "MT6.7") != invocation.Contains("\"+mt63\"", StringComparison.Ordinal) ||
        (design is "MT6.4" or "MT6.5" or "MT6.6" or "MT6.7") != invocation.Contains("\"+mt64\"", StringComparison.Ordinal) ||
        (design is "MT6.5" or "MT6.6" or "MT6.7") != invocation.Contains("\"+mt65\"", StringComparison.Ordinal) ||
        (design is "MT6.6" or "MT6.7") != invocation.Contains("\"+mt66\"", StringComparison.Ordinal) ||
        (design == "MT6.7") != invocation.Contains("\"+mt67\"", StringComparison.Ordinal))
        throw new InvalidDataException("Firmware selection mismatch for " + design);
}

static Sample Parse(string[] lines, string design, bool busy)
{
    var pass = lines.Single(s => s.Contains("PASS banks=", StringComparison.Ordinal));
    var direct = lines.SingleOrDefault(s => s.Contains("DIRECT attempts=", StringComparison.Ordinal));
    int count = direct == null ? 0 : Field(direct, "yields");
    int cycles = Field(pass, "cycles");
    VerifyFirmware(lines, design);
    if (cycles <= 0 || Field(pass,"irq") != 24 || Field(pass,"banks") != (design == "RAM" ? 0 : 4) ||
        Field(pass,"normal") != (design == "RAM" ? 0 : 1) ||
        Field(pass,"returns")+count != (busy ? 514 : 130) ||
        (design is "MT6.1" or "MT6.2" or "MT6.3" or "MT6.4" or "MT6.5" or "MT6.6" or "MT6.7") != (count > 0)) throw new InvalidDataException(design);
    return new(cycles, Field(pass,"ack_sum"), Field(pass,"ack_max"), count, direct == null ? 0 : Field(direct,"sum"));
}

// All timing fields use simulated cycles.
readonly record struct Sample(int Cycles, int Ack, int Peak, int DirectCount, int DirectCycles);
