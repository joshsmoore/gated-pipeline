# frozen_string_literal: true

require "rspec"
require "tmpdir"
require "json"
require "fileutils"
require "stringio"
require "open3"
require "rbconfig"

# bin/plan-review freezes each plan round as a numbered revision and renders it
# with a diff against the round before, so the human reviews changes, not rereads.
load File.expand_path("../bin/plan-review", __dir__)

RSpec.describe PlanReview do
  let(:feature) do
    <<~GHERKIN
      Feature: Export a resume

        @AC-1 @P1
        Scenario: Export to PDF
          Given a saved resume
          When I click "Export PDF"
          Then a PDF downloads

        @AC-2 @P2 @non-ui
        Scenario: Export job retries
          Given the renderer fails once
          When the export job runs
          Then it retries and succeeds
    GHERKIN
  end

  describe ".parse" do
    subject(:scenarios) { described_class.parse(feature)["scenarios"] }

    it "reads the id, priority and layer from each scenario's tags" do
      expect(scenarios.map { |s| s.slice("id", "priority", "layer") }).to eq(
        [{ "id" => "AC-1", "priority" => "P1", "layer" => "ui" },
         { "id" => "AC-2", "priority" => "P2", "layer" => "non-ui" }]
      )
    end

    it "collects the steps under each scenario" do
      expect(scenarios.first["steps"]).to eq(['Given a saved resume', 'When I click "Export PDF"', "Then a PDF downloads"])
    end
  end

  describe ".parse with outlines and doc strings" do
    it "does not give an Examples block's tags to the next scenario" do
      text = <<~GHERKIN
        Feature: F
          @AC-1 @P2
          Scenario Outline: A <n>
            Given <n>
            Then ok
            @P1
            Examples:
              | n |
              | 1 |

          @AC-2
          Scenario: B
            Given x
            Then y
      GHERKIN
      parsed = described_class.parse(text)
      expect(parsed["scenarios"].last["priority"]).to be_nil
      expect(described_class.lint(parsed)).to include(a_string_matching(/B\): no priority tag/))
    end

    it "ignores lines inside a doc string" do
      text = <<~GHERKIN
        Feature: F
          @AC-1 @P1
          Scenario: A
            Given a note:
              """
              @AC-9 @P3
              """
            Then ok
      GHERKIN
      expect(described_class.parse(text)["scenarios"].map { |sc| [sc["id"], sc["priority"]] }).to eq([%w[AC-1 P1]])
    end
  end

  describe ".parse with Feature and Rule tags" do
    let(:text) do
      <<~GHERKIN
        @P2
        Feature: F
          @non-ui
          Rule: background export job
            @AC-1
            Scenario: Retries
              Given x
              Then y

          Rule: screen
            @AC-2 @P1
            Scenario: Shows
              Given x
              Then y
      GHERKIN
    end

    it "lets a scenario's own priority win over an inherited one" do
      expect(described_class.parse(text)["scenarios"].last["priority"]).to eq("P1")
    end

    it "gives each scenario its Feature's and Rule's tags" do
      expect(described_class.parse(text)["scenarios"].map { |sc| sc.slice("id", "priority", "layer") })
        .to eq([{ "id" => "AC-1", "priority" => "P2", "layer" => "non-ui" },
                { "id" => "AC-2", "priority" => "P1", "layer" => "ui" }])
    end

    it "flags an id on a Rule, where it can't name one scenario" do
      parsed = described_class.parse(text.sub("@non-ui", "@non-ui @AC-9"))
      expect(described_class.lint(parsed)).to include(a_string_matching(/@AC-9 on a Rule/))
    end
  end

  describe ".parse with Background and Examples" do
    it "does not give a later Background's steps to the scenario before it" do
      text = <<~GHERKIN
        Feature: F
          @AC-1 @P1
          Scenario: a
            Given x

          Rule: r
            Background:
              Then bg
            @AC-2 @P1
            Scenario: b
              Then y
      GHERKIN
      expect(described_class.lint(described_class.parse(text))).to include(a_string_matching(/\(a\): no Then step/))
    end

    it "applies an Examples block's tags to its outline" do
      text = <<~GHERKIN
        Feature: F
          @AC-1 @P2
          Scenario Outline: retries <n>
            Given <n>
            Then ok
            @non-ui
            Examples:
              | n |
              | 1 |
      GHERKIN
      expect(described_class.parse(text)["scenarios"].first["layer"]).to eq("non-ui")
    end
  end

  describe ".lint" do
    def errors_for(text)
      described_class.lint(described_class.parse(text))
    end

    it "passes a well-formed feature" do
      expect(errors_for(feature)).to be_empty
    end

    it "flags a scenario with no id" do
      expect(errors_for(feature.sub("@AC-1 ", ""))).to include(a_string_matching(/no @AC-<n> id/))
    end

    it "flags a scenario with no priority" do
      expect(errors_for(feature.sub(" @P1", ""))).to include(a_string_matching(/no priority tag/))
    end

    it "flags a duplicated id" do
      expect(errors_for(feature.sub("@AC-2", "@AC-1"))).to include("@AC-1 is used by 2 scenarios")
    end

    it "flags a scenario with no Then" do
      expect(errors_for(feature.sub("Then a PDF downloads", "And a PDF downloads"))).to include(a_string_matching(/no Then step/))
    end
  end

  describe ".run" do
    let(:root) { Dir.mktmpdir }
    let(:dir) { File.join(root, "specs", "099-x") }
    let(:review) { File.join(dir, "plan-review") }

    before do
      FileUtils.mkdir_p(dir)
      File.write(File.join(dir, "acceptance.feature"), feature)
      File.write(File.join(dir, "plan.md"), "# Plan\n\nOne commit.\n")
      ENV["CLAUDE_PROJECT_DIR"] = root
    end

    after { ENV.delete("CLAUDE_PROJECT_DIR") }

    def publish(note)
      expect { described_class.run(["--slug", "099-x", "--note", note]) }.to output.to_stdout
    end

    it "writes revision 1 with a snapshot of its sources" do
      publish("first draft")
      expect(File.read(File.join(review, "rev-1", "src", "plan.md"))).to include("One commit.")
    end

    it "puts the diff against the previous revision into the next page" do
      publish("first draft")
      File.write(File.join(dir, "plan.md"), "# Plan\n\nTwo commits.\n")
      publish("split the work")
      html = File.read(File.join(review, "index.html"))
      expect(html).to include("-One commit.").and include("+Two commits.")
    end

    it "keeps every earlier revision's diff on the page" do
      publish("first draft")
      File.write(File.join(dir, "plan.md"), "# Plan\n\nTwo commits.\n")
      publish("split the work")
      File.write(File.join(dir, "plan.md"), "# Plan\n\nThree commits.\n")
      publish("split again")
      expect(File.read(File.join(review, "index.html"))).to include("+Two commits.").and include("+Three commits.")
    end

    it "records each revision's note in the history" do
      publish("first draft")
      File.write(File.join(dir, "plan.md"), "# Plan\n\nTwo commits.\n")
      publish("split the work")
      history = JSON.parse(File.read(File.join(review, "revisions.json")))
      expect(history.map { |h| [h["revision"], h["note"], h["changed"]] }).to eq([[1, "first draft", %w[acceptance.feature plan.md]], [2, "split the work", ["plan.md"]]])
    end

    it "records the review comments a revision answers and shows them on the page" do
      publish("first draft")
      File.write(File.join(dir, "plan.md"), "# Plan\n\nTwo commits.\n")
      file = File.join(root, "comments.json")
      File.write(file, JSON.generate([{ "thread" => "t1", "author" => "Josh", "where" => "AC-1",
                                        "comment" => "10s is too tight", "disposition" => "applied",
                                        "response" => "Budget raised to 15s", "extra" => "dropped" }]))
      expect { described_class.run(["--slug", "099-x", "--note", "comments", "--comments", file]) }.to output.to_stdout
      history = JSON.parse(File.read(File.join(review, "revisions.json")))
      expect(history.last["comments"]).to eq([{ "thread" => "t1", "author" => "Josh", "where" => "AC-1",
                                                "comment" => "10s is too tight", "disposition" => "applied",
                                                "response" => "Budget raised to 15s" }])
      expect(File.read(File.join(review, "index.html"))).to include("Budget raised to 15s")
    end

    it "refuses a comment with an unknown disposition" do
      file = File.join(root, "comments.json")
      File.write(file, JSON.generate([{ "thread" => "t1", "disposition" => "done", "response" => "x" }]))
      expect { expect(described_class.run(["--slug", "099-x", "--note", "x", "--comments", file])).to eq(1) }
        .to output(/disposition must be one of/).to_stderr
    end

    it "refuses a comment with no response" do
      file = File.join(root, "comments.json")
      File.write(file, JSON.generate([{ "thread" => "t1", "disposition" => "applied" }]))
      expect { expect(described_class.run(["--slug", "099-x", "--note", "x", "--comments", file])).to eq(1) }
        .to output(/no response/).to_stderr
    end

    it "diffs against the nearest earlier revision when one was withdrawn" do
      publish("first draft")
      File.write(File.join(dir, "plan.md"), "# Plan\n\nTwo commits.\n")
      publish("second")
      FileUtils.rm_rf(File.join(review, "rev-2"))
      File.write(File.join(dir, "plan.md"), "# Plan\n\nThree commits.\n")
      publish("third")
      expect(File.read(File.join(review, "index.html"))).to include("-One commit.").and include("+Three commits.")
    end

    it "names the revision a diff is really against when one was withdrawn" do
      publish("first draft")
      File.write(File.join(dir, "plan.md"), "# Plan\n\nTwo commits.\n")
      publish("second")
      FileUtils.rm_rf(File.join(review, "rev-2"))
      File.write(File.join(dir, "plan.md"), "# Plan\n\nThree commits.\n")
      publish("third")
      history = JSON.parse(File.read(File.join(review, "revisions.json")))
      expect(history.map { |h| h["base"] }).to eq([nil, 1, 1])
    end

    it "finds its revisions when the project path holds glob characters" do
      odd = File.join(root, "pr1 [v2] {x}")
      FileUtils.mkdir_p(File.join(odd, "specs"))
      FileUtils.mv(dir, File.join(odd, "specs", "099-x"))
      ENV["CLAUDE_PROJECT_DIR"] = odd
      publish("first draft")
      expect { expect(described_class.run(["--slug", "099-x", "--note", "again"])).to eq(1) }.to output(/nothing changed since rev 1/).to_stderr
    end

    it "never reuses the number of a withdrawn revision" do
      publish("first draft")
      File.write(File.join(dir, "plan.md"), "# Plan\n\nTwo commits.\n")
      publish("second")
      FileUtils.rm_rf(File.join(review, "rev-2"))
      File.write(File.join(dir, "plan.md"), "# Plan\n\nThree commits.\n")
      publish("third")
      expect(JSON.parse(File.read(File.join(review, "revisions.json"))).map { |h| h["revision"] }).to eq([1, 2, 3])
    end

    context "with a plan lease" do
      def render(*extra)
        described_class.run(["--slug", "099-x", "--note", "n", *extra])
      end

      before { expect { described_class.run(["--slug", "099-x", "--claim", "abc"]) }.to output.to_stdout }

      it "refuses a render that does not name the lease" do
        expect { expect(render).to eq(1) }.to output(/held by another session/).to_stderr
      end

      it "renders for the lease holder" do
        expect { expect(render("--lease", "abc")).to eq(0) }.to output(/"revision":1/).to_stdout
      end

      it "refuses another session's claim" do
        expect { expect(described_class.run(["--slug", "099-x", "--claim", "xyz"])).to eq(1) }.to output(/held by another session/).to_stderr
      end

      it "lets the human hand the lease over with --force" do
        expect { described_class.run(["--slug", "099-x", "--claim", "xyz", "--force"]) }.to output(/xyz/).to_stdout
        expect { expect(render("--lease", "xyz")).to eq(0) }.to output.to_stdout
      end

      it "lapses, so a dead session cannot block the feature" do
        path = File.join(review, "lease.json")
        File.write(path, JSON.generate(JSON.parse(File.read(path)).merge("expires" => (Time.now - 1).utc.iso8601)))
        expect { expect(render).to eq(0) }.to output.to_stdout
      end

      it "is given back by its holder" do
        expect(described_class.run(["--slug", "099-x", "--release", "abc"])).to eq(0)
        expect { expect(render).to eq(0) }.to output.to_stdout
      end
    end

    it "checks the lease while holding the lock, so a claim can't slip in between" do
      checked_locked = nil
      allow(described_class).to receive(:lease_holder).and_wrap_original do |m, *args|
        lock = File.open(File.join(review, ".lock"), File::RDWR | File::CREAT)
        checked_locked = !lock.flock(File::LOCK_EX | File::LOCK_NB)
        lock.close
        m.call(*args)
      end
      FileUtils.mkdir_p(review)
      expect { described_class.run(["--slug", "099-x", "--note", "n"]) }.to output.to_stdout
      expect(checked_locked).to be(true)
    end

    it "refuses to render while another render holds the lock" do
      FileUtils.mkdir_p(review)
      File.open(File.join(review, ".lock"), File::RDWR | File::CREAT) do |held|
        held.flock(File::LOCK_EX)
        expect { expect(described_class.run(["--slug", "099-x", "--note", "n"])).to eq(1) }.to output(/another plan-review/).to_stderr
      end
    end

    describe "--find-specs" do
      def git(*args)
        system("git", "-C", root, *args, out: File::NULL, err: File::NULL) || raise("git #{args.join(' ')} failed")
      end

      def found(*dirs)
        out = StringIO.new
        $stdout = out
        described_class.run(["--slug", "099-x", "--find-specs", "--spec-dirs", (dirs.empty? ? ["spec/system"] : dirs).join(",")])
        JSON.parse(out.string)
      ensure
        $stdout = STDOUT
      end

      def write(path, text)
        FileUtils.mkdir_p(File.dirname(File.join(root, path)))
        File.write(File.join(root, path), text)
      end

      before do
        git("init", "-q", "-b", "main")
        git("config", "user.email", "t@example.com")
        git("config", "user.name", "t")
        write("spec/system/old_spec.rb", "it \"AC-1: an older feature\" do end\nit \"012/AC-1: feature 012\" do end\n")
        git("add", "-A")
        git("commit", "-q", "-m", "base")
      end

      it "finds a scenario only by this feature's reference, never a bare or other feature's id" do
        expect(found["missing"]).to eq(%w[AC-1 AC-2])
        expect(found["scenarios"].map { |r| r["ref"] }).to eq(%w[099/AC-1 099/AC-2])
      end

      it "finds specs committed or not, in any file" do
        write("spec/system/old_spec.rb", "it \"AC-1: an older feature\" do end\nit \"099/AC-1: exports\" do end\n")
        git("add", "-A")
        git("commit", "-q", "-m", "spec")
        write("spec/system/retry_spec.rb", "@099/AC-2\nScenario: retries\n")
        expect(found["scenarios"].map { |r| [r["id"], r["files"]] })
          .to eq([["AC-1", ["spec/system/old_spec.rb"]], ["AC-2", ["spec/system/retry_spec.rb"]]])
      end

      it "matches the reference exactly" do
        write("spec/system/x_spec.rb", "it \"099/AC-12: a\" do end\nit \"1099/AC-1: b\" do end\nit \"099/AC-1a: c\" do end\n")
        expect(found["missing"]).to eq(%w[AC-1 AC-2])
      end

      it "skips ignored files and planning dirs" do
        write(".gitignore", "spec/system/tmp/\n")
        write("spec/system/tmp/x_spec.rb", "099/AC-1\n")
        File.write(File.join(dir, "design.md"), "099/AC-1 and 099/AC-2\n")
        expect(found("spec/system", ".")["missing"]).to eq(%w[AC-1 AC-2])
      end

      it "takes spec dirs written with ./, as absolute paths, or as the root itself" do
        write("tests/export.spec.ts", "test(\"099/AC-1: exports\", () => {})\n")
        ["./tests/", File.join(root, "tests"), "."].each do |d|
          expect(found(d)["scenarios"].first["files"]).to eq(["tests/export.spec.ts"])
        end
      end

      it "finds a spec whose name has a quote or a backslash" do
        write("spec/system/export \"pdf\"\\x_spec.rb", "it \"099/AC-1: exports\" do end\n")
        expect(found["scenarios"].first["files"]).to eq(["spec/system/export \"pdf\"\\x_spec.rb"])
      end

      it "keeps a non-ASCII spec path as written" do
        write("spec/system/café_spec.rb", "it \"099/AC-1: exports\" do end\n")
        expect(found["scenarios"].first["files"]).to eq(["spec/system/café_spec.rb"])
      end

      it "works outside git" do
        FileUtils.rm_rf(File.join(root, ".git"))
        write("spec/system/export_spec.rb", "it \"099/AC-1: exports\" do end\n")
        expect(found["scenarios"].first["files"]).to eq(["spec/system/export_spec.rb"])
      end

      it "uses the whole slug as the key when it has no number" do
        FileUtils.mv(dir, File.join(root, "specs", "export"))
        write("spec/system/export_spec.rb", "it \"export/AC-1: exports\" do end\n")
        out = StringIO.new
        $stdout = out
        described_class.run(["--slug", "export", "--find-specs", "--spec-dirs", "spec/system"])
        $stdout = STDOUT
        expect(JSON.parse(out.string)["missing"]).to eq(%w[AC-2])
      end

      it "shares one lease between a checkout and its worktrees" do
        wt = File.join(Dir.mktmpdir, "wt")
        git("worktree", "add", "-q", "--detach", wt)
        expect { described_class.run(["--slug", "099-x", "--claim", "main-session"]) }.to output.to_stdout
        expect { expect(described_class.run(["--slug", "099-x", "--claim", "wt-session", "--root", wt])).to eq(1) }
          .to output(/held by another session/).to_stderr
      end
    end

    it "reads a feature file saved with a byte-order mark" do
      File.write(File.join(dir, "acceptance.feature"), "\uFEFF" + File.read(File.join(dir, "acceptance.feature")))
      expect(described_class.run(["--slug", "099-x", "--lint"])).to eq(0)
    end

    it "renders a source holding bytes that are not UTF-8" do
      File.binwrite(File.join(dir, "plan.md"), "caf\xE9\n".b)
      publish("first draft")
      expect(File.read(File.join(review, "index.html"), mode: "r:UTF-8")).to include("caf\uFFFD")
    end

    it "leaves no snapshot or history behind when the page fails to render" do
      allow(described_class).to receive(:render).and_raise("boom")
      expect { described_class.run(["--slug", "099-x", "--note", "n"]) }.to raise_error("boom")
      expect(Dir.exist?(File.join(review, "rev-1", "src")) || File.exist?(File.join(review, "revisions.json"))).to be(false)
      allow(described_class).to receive(:render).and_call_original
      publish("again")
      expect(File).to exist(File.join(review, "index.html"))
    end

    it "takes a non-ASCII note when the shell has no locale" do
      script = File.expand_path("../bin/plan-review", __dir__)
      env = { "PATH" => ENV["PATH"], "HOME" => ENV["HOME"], "CLAUDE_PROJECT_DIR" => root }
      _out, err, status = Open3.capture3(env, RbConfig.ruby, script, "--slug", "099-x", "--note", "First draft — review…", unsetenv_others: true)
      expect([status.exitstatus, err]).to eq([0, ""])
      expect(JSON.parse(File.read(File.join(review, "revisions.json"), mode: "r:UTF-8")).last["note"]).to eq("First draft — review…")
    end

    it "reads non-ASCII Gherkin when the shell has no locale" do
      File.write(File.join(dir, "acceptance.feature"), feature.sub("a PDF downloads", "I see \"Preparing your PDF…\""), mode: "w:UTF-8")
      script = File.expand_path("../bin/plan-review", __dir__)
      env = { "PATH" => ENV["PATH"], "HOME" => ENV["HOME"], "CLAUDE_PROJECT_DIR" => root }
      out, err, status = Open3.capture3(env, RbConfig.ruby, script, "--slug", "099-x", "--scenarios", unsetenv_others: true)
      expect([status.exitstatus, err]).to eq([0, ""])
      expect(JSON.parse(out).size).to eq(2)
    end

    it "freezes the heavy lane's data model and contracts with each revision" do
      File.write(File.join(dir, "data-model.md"), "# Data model\n\nexports.status\n")
      FileUtils.mkdir_p(File.join(dir, "contracts"))
      File.write(File.join(dir, "contracts", "export.yaml"), "openapi: 3.1.0\n")
      expect { described_class.run(["--slug", "099-x", "--note", "one"]) }.to output.to_stdout
      File.write(File.join(dir, "data-model.md"), "# Data model\n\nexports.state\n")
      expect { described_class.run(["--slug", "099-x", "--note", "two"]) }.to output(/"changed":\["data-model.md"\]/).to_stdout
      expect(File.read(File.join(review, "rev-1", "src", "contracts", "export.yaml"))).to eq("openapi: 3.1.0\n")
      expect(File.read(File.join(review, "index.html"))).to include("Contract: export.yaml")
    end

    it "never reuses a number another checkout of the repo already made" do
      system("git", "-C", root, "init", "-q", out: File::NULL)
      expect { described_class.run(["--slug", "099-x", "--note", "one"]) }.to output.to_stdout
      FileUtils.rm_rf(review)
      expect { described_class.run(["--slug", "099-x", "--note", "elsewhere"]) }.to output(/"revision":2/).to_stdout
    end

    describe "project root" do
      it "treats an empty CLAUDE_PROJECT_DIR as unset" do
        ENV["CLAUDE_PROJECT_DIR"] = ""
        Dir.chdir(root) { expect(described_class.run(["--slug", "099-x", "--lint"])).to eq(0) }
      end

      it "prefers the current directory when it holds the feature" do
        ENV["CLAUDE_PROJECT_DIR"] = Dir.mktmpdir
        Dir.chdir(root) { expect(described_class.run(["--slug", "099-x", "--lint"])).to eq(0) }
      end

      it "takes --root over everything" do
        ENV["CLAUDE_PROJECT_DIR"] = Dir.mktmpdir
        expect(described_class.run(["--slug", "099-x", "--lint", "--root", root])).to eq(0)
      end
    end

    it "refuses a revision in which nothing changed" do
      publish("first draft")
      expect { expect(described_class.run(["--slug", "099-x", "--note", "again"])).to eq(1) }.to output(/nothing changed/).to_stderr
    end

    it "refuses to render a feature that fails lint" do
      File.write(File.join(dir, "acceptance.feature"), feature.sub("@AC-1 ", ""))
      expect { expect(described_class.run(["--slug", "099-x", "--note", "x"])).to eq(1) }.to output(/failed lint/).to_stderr
    end

    it "keeps an HTML comment opener in a source out of the page's data block" do
      File.write(File.join(dir, "plan.md"), "<!-- <script src=x> -->\n")
      publish("first draft")
      data = File.read(File.join(review, "index.html"))[%r{<script id="data" type="application/json">(.*?)</script>}m, 1]
      expect(data).not_to include("<")
      expect(JSON.parse(data)["sources"]["plan.md"]).to eq("<!-- <script src=x> -->\n")
    end

    it "keeps a closing script tag in a source from ending the page's data block" do
      File.write(File.join(dir, "plan.md"), "</script><b>x</b>\n")
      publish("first draft")
      expect(File.read(File.join(review, "index.html"))).not_to include("</script><b>")
    end
  end
end
