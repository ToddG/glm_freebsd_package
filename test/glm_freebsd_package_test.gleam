import birdie
import filepath
import gleam/erlang/application
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam/string
import gleeunit
import glm_freebsd_package/packager
import simplifile
import temporary
import tom

pub fn main() -> Nil {
  gleeunit.main()
}

// path to the default templates, relative to the app's priv directory
pub const default_templates_path = "templates/freebsd"

pub fn gleam_toml_text() -> String {
  "
name = \"example\"
version = \"1.0.0\"
description = \"description\"

[freebsd]
pkg_origin=\"example_company/example\"
pkg_comment=\"A simple one-line comment about this packge.\"
pkg_arch=\"freebsd:15:x86:64\"
pkg_www=\"https://github.com/toddg/some_repo\"
pkg_license_logic=\"single\"
pkg_licenses=[\"MIT\"]
pkg_description = \"\"\"
line 01 : multi-line-package description....
line 02 : multi-line-package description....
line 03 : multi-line-package description....
line 04 : multi-line-package description....
line 05 : multi-line-package description....
\"\"\"
pkg_maintainer = \"package_maintainer@example.com\"
pkg_config_dir = \"/tmp/example\"
pkg_env_file = \"example.env\"
pkg_user_name = \"example\"
pkg_user_uid = \"1234\"
pkg_proc_name = \"beam.smp\"
pkg_path_extensions = \"/usr/local/lib/erlang28/bin\"
pkg_var_dir=\"/var/example\"
pkg_prefix= \"/usr/local\"
pkg_command=\"entrypoint.sh\"
pkg_command_args=\"run\"
pkg_daemon_flags=\"\"
pkg_plist_lines=[
  {
    type=\"file\",
    src=\"test/data/wibble.txt\",
    dest=\"/usr/local/wibble/wibble.txt\",
    mode=\"0700\",
    owner=\"\",
    group=\"\",
  },
  {
    type=\"directory\",
    src_dir=\"test/data/baz\",
    dest_dir=\"/usr/local/wobble\",
    mode=\"0700\",
    owner=\"\",
    group=\"\",
  },
  {
    type=\"dir_directive\",
    path=\"/usr/local/wibble\"
  },
  {
    type=\"dir_directive\",
    path=\"/usr/local/wibble/sub\"
  },
  {
    type=\"include_directive\",
    path=\"relative_path_to_another_plist_file\"
  }
]

[[freebsd.dependencies]]
name = \"vim\"
version = \"9.2.0204\"
origin = \"editors/vim\"

[[freebsd.dependencies]]
name = \"tree\"
version = \"2.2.1\"
origin = \"sysutils/tree\"

[[freebsd.pairs]]
key = \"key1\"
value = \"value1\"

[[freebsd.pairs]]
key = \"key2\"
value = \"value2\"
"
}

/// Minimal valid gleam.toml: only the required [freebsd] keys are present,
/// everything else should take its default value.
pub fn minimal_toml_text() -> String {
  "
name = \"example\"
version = \"1.0.0\"

[freebsd]
pkg_comment = \"A simple one-line comment about this package.\"
pkg_www = \"https://example.com\"
pkg_description = \"description\"
pkg_maintainer = \"maintainer@example.com\"
pkg_config_dir = \"/tmp/example\"
"
}

fn default_templates_dir() -> String {
  let assert Ok(priv_dir) = application.priv_directory("glm_freebsd_package")
  filepath.join(priv_dir, default_templates_path)
}

fn config_from_text(text: String) -> packager.Config {
  let assert Ok(toml_dict) = tom.parse(text)
  let assert Ok(cfg) = packager.new_config(toml_dict)
  cfg
}

/// Creates the local app fixture used by staging tests.
/// Returns #(app_dir, erlang_shipment_dir).
fn setup_app_fixture(temp_dir: String) -> #(String, String) {
  let app_dir = filepath.join(temp_dir, "app")
  let erlang_shipment_dir = filepath.join(app_dir, "build/erlang-shipment")
  let assert Ok(_) = simplifile.create_directory_all(erlang_shipment_dir)
  let assert Ok(_) =
    simplifile.append(
      filepath.join(erlang_shipment_dir, "dummy_shipment_file"),
      "# dummy file",
    )
  let data_dir = filepath.join(app_dir, "test/data")
  let baz_dir = filepath.join(data_dir, "baz")
  let assert Ok(_) = simplifile.create_directory_all(baz_dir)
  let assert Ok(_) =
    simplifile.append(filepath.join(data_dir, "wibble.txt"), "# wibble")
  let assert Ok(_) =
    simplifile.append(filepath.join(baz_dir, "wobble.txt"), "# wobble")
  #(app_dir, erlang_shipment_dir)
}

fn assert_expected_metadata_files(metadata_dir: String) {
  let assert Ok(metadata_files) = simplifile.get_files(metadata_dir)
  let file_names_set =
    metadata_files |> list.map(filepath.base_name) |> set.from_list
  assert set.contains(file_names_set, "+MANIFEST")
  assert set.contains(file_names_set, "+POST_INSTALL")
  assert set.contains(file_names_set, "+PRE_DEINSTALL")
  assert set.contains(file_names_set, "rc")
  assert set.contains(file_names_set, "rc_conf")
  assert set.contains(file_names_set, "pkg-plist")
}

fn birdie_file_contents(dir: String, f: String, title_prefix: String) {
  let assert Ok(contents) = simplifile.read(filepath.join(dir, f))
  contents |> birdie.snap(title_prefix <> f)
}

/// Snapshot every file in dir. Relative paths are sorted for deterministic
/// snapshot ordering regardless of filesystem ordering from get_files.
fn snapshot_dir(dir: String, title_prefix: String) {
  let assert Ok(files) = simplifile.get_files(dir)
  let dir_len = string.length(dir)
  files
  |> list.map(string.drop_start(_, dir_len))
  |> list.sort(string.compare)
  |> list.each(fn(f) { birdie_file_contents(dir, f, title_prefix) })
}

fn count_exact_lines(lines: List(String), target: String) -> Int {
  lines |> list.filter(fn(line) { line == target }) |> list.length
}

// gleeunit test functions end in `_test`
pub fn load_toml_test() {
  let assert Ok(_) =
    temporary.create(temporary.file(), fn(file) {
      let assert Ok(_) = simplifile.write(gleam_toml_text(), to: file)
      let assert Ok(toml) = packager.load_toml(file)
      let assert Ok(config) = packager.new_config(toml)
      assert config.app_name == "example"
      assert config.app_version == "1.0.0"
      assert config.pkg_user_name == "example"
      assert config.pkg_user_uid == Some("1234")
      assert config.pkg_description |> string.starts_with("line 01")
      assert config.pkg_maintainer == "package_maintainer@example.com"
      assert config.pkg_config_dir == "/tmp/example"
      assert config.pkg_origin == "example_company/example"
      assert config.pkg_comment
        == "A simple one-line comment about this packge."
      assert config.pkg_arch == "freebsd:15:x86:64"
      assert config.pkg_www == "https://github.com/toddg/some_repo"
      assert config.pkg_license_logic == "single"
      assert config.pkg_licenses == ["MIT"]
      assert config.pkg_env_file == "example.env"
      assert config.pkg_proc_name == "beam.smp"
      assert config.pkg_path_extensions == "/usr/local/lib/erlang28/bin"
      assert config.pkg_var_dir == "/var/example"
      assert config.pkg_prefix == "/usr/local"
      assert config.pkg_command == "entrypoint.sh"
      assert config.pkg_command_args == "run"
      assert config.pkg_daemon_flags == ""
      assert config.pkg_root_dir == None
      assert list.length(config.pkg_plist_lines) == 5
      assert list.length(config.pkg_dependencies) == 2
      list.each(config.pkg_dependencies, fn(dep) {
        case dep.name {
          "vim" -> {
            assert dep.version == "9.2.0204"
            assert dep.origin == "editors/vim"
          }
          "tree" -> {
            assert dep.version == "2.2.1"
            assert dep.origin == "sysutils/tree"
          }
          _ -> panic as "unexpected dependency"
        }
      })
      assert list.length(config.pkg_pairs) == 2
      list.each(config.pkg_pairs, fn(p) {
        case p.key {
          "key1" -> {
            assert p.value == "value1"
          }
          "key2" -> {
            assert p.value == "value2"
          }
          _ -> {
            panic as "unexpected pair"
          }
        }
      })
      Nil
    })
  Nil
}

pub fn new_config_defaults_test() {
  let config = config_from_text(minimal_toml_text())
  assert config.app_name == "example"
  assert config.app_version == "1.0.0"
  assert config.pkg_user_name == "root"
  assert config.pkg_user_uid == None
  assert config.pkg_root_dir == None
  assert config.pkg_origin == "private/example"
  assert config.pkg_arch == "freebsd:15:x86:64"
  assert config.pkg_license_logic == "single"
  assert config.pkg_licenses == ["PRIVATE"]
  assert config.pkg_dependencies == []
  assert config.pkg_pairs == []
  assert config.pkg_plist_lines == []
  assert config.pkg_proc_name == "/usr/local/lib/erlang28/*/bin/beam.smp"
  assert config.pkg_path_extensions == "/usr/local/lib/erlang28/bin"
  assert config.pkg_var_dir == "/var/example"
  assert config.pkg_env_file == "example.env"
  assert config.pkg_prefix == "/usr/local"
  assert config.pkg_command == "entrypoint.sh"
  assert config.pkg_command_args == "run"
  assert config.pkg_daemon_flags == ""
}

pub fn new_config_unexpected_plist_type_test() {
  let text =
    minimal_toml_text() <> "\npkg_plist_lines = [{ type = \"bogus\" }]\n"
  let assert Ok(toml_dict) = tom.parse(text)
  let assert Error(packager.UnexpectedPlistLineType("bogus")) =
    packager.new_config(toml_dict)
}

pub fn run_missing_gleam_toml_test() {
  let assert Ok(_) =
    temporary.create(temporary.directory(), fn(temp_dir) {
      let app_dir = filepath.join(temp_dir, "app")
      let assert Ok(_) = simplifile.create_directory_all(app_dir)
      let result =
        packager.run(
          app_dir,
          default_templates_dir(),
          Error(Nil),
          filepath.join(temp_dir, "staging"),
          filepath.join(temp_dir, "output"),
        )
      let assert Error(packager.MissingGleamTomlFile(_)) = result
      Nil
    })
  Nil
}

pub fn run_missing_default_templates_test() {
  let assert Ok(_) =
    temporary.create(temporary.directory(), fn(temp_dir) {
      let app_dir = filepath.join(temp_dir, "app")
      let assert Ok(_) = simplifile.create_directory_all(app_dir)
      let assert Ok(_) =
        simplifile.write(
          gleam_toml_text(),
          to: filepath.join(app_dir, "gleam.toml"),
        )
      let result =
        packager.run(
          app_dir,
          filepath.join(temp_dir, "missing_templates"),
          Error(Nil),
          filepath.join(temp_dir, "staging"),
          filepath.join(temp_dir, "output"),
        )
      let assert Error(packager.MissingDefaultTemplatesDir(_)) = result
      Nil
    })
  Nil
}

pub fn run_missing_erlang_shipment_test() {
  let assert Ok(_) =
    temporary.create(temporary.directory(), fn(temp_dir) {
      let app_dir = filepath.join(temp_dir, "app")
      let assert Ok(_) = simplifile.create_directory_all(app_dir)
      let assert Ok(_) =
        simplifile.write(
          gleam_toml_text(),
          to: filepath.join(app_dir, "gleam.toml"),
        )
      let result =
        packager.run(
          app_dir,
          default_templates_dir(),
          Error(Nil),
          filepath.join(temp_dir, "staging"),
          filepath.join(temp_dir, "output"),
        )
      let assert Error(packager.MissingErlangShipmentDir(_)) = result
      Nil
    })
  Nil
}

pub fn gen_staging_missing_source_file_test() {
  let assert Ok(_) =
    temporary.create(temporary.directory(), fn(temp_dir) {
      let #(app_dir, erlang_shipment_dir) = setup_app_fixture(temp_dir)
      let toml_text =
        minimal_toml_text()
        <> "\npkg_plist_lines = [{ type = \"file\", src = \"test/data/does_not_exist.txt\", dest = \"/usr/local/nope.txt\", mode = \"0644\", owner = \"root\", group = \"wheel\" }]\n"
      let cfg = config_from_text(toml_text)
      let result =
        packager.gen_staging(
          cfg,
          app_dir,
          filepath.join(temp_dir, "metadata"),
          filepath.join(temp_dir, "staging"),
          default_templates_dir(),
          Error(Nil),
          erlang_shipment_dir,
        )
      let assert Error(packager.MissingSourceFile(_)) = result
      Nil
    })
  Nil
}

pub fn gen_staging_test() {
  let assert Ok(_) =
    temporary.create(temporary.directory(), fn(temp_dir) {
      let #(app_dir, erlang_shipment_dir) = setup_app_fixture(temp_dir)
      let cfg = config_from_text(gleam_toml_text())
      let metadata_dir = filepath.join(temp_dir, "metadata")
      let staging_dir = filepath.join(temp_dir, "staging")
      let assert Ok(_) =
        packager.gen_staging(
          cfg,
          app_dir,
          metadata_dir,
          staging_dir,
          default_templates_dir(),
          Error(Nil),
          erlang_shipment_dir,
        )
      assert_expected_metadata_files(metadata_dir)
      snapshot_dir(metadata_dir, "standard_templates_")
      snapshot_dir(staging_dir, "standard_staging_files_")
      Nil
    })
  Nil
}

/// Running gen_staging twice against the same metadata_dir must not duplicate
/// plist entries (the plist is reset at the start of gen_staging).
pub fn gen_staging_is_idempotent_test() {
  let assert Ok(_) =
    temporary.create(temporary.directory(), fn(temp_dir) {
      let #(app_dir, erlang_shipment_dir) = setup_app_fixture(temp_dir)
      let cfg = config_from_text(gleam_toml_text())
      let metadata_dir = filepath.join(temp_dir, "metadata")
      let staging_dir = filepath.join(temp_dir, "staging")
      let assert Ok(_) =
        packager.gen_staging(
          cfg,
          app_dir,
          metadata_dir,
          staging_dir,
          default_templates_dir(),
          Error(Nil),
          erlang_shipment_dir,
        )
      let assert Ok(first_plist) =
        simplifile.read(filepath.join(metadata_dir, "pkg-plist"))
      let assert Ok(_) =
        packager.gen_staging(
          cfg,
          app_dir,
          metadata_dir,
          staging_dir,
          default_templates_dir(),
          Error(Nil),
          erlang_shipment_dir,
        )
      let assert Ok(second_plist) =
        simplifile.read(filepath.join(metadata_dir, "pkg-plist"))
      assert first_plist == second_plist
      let lines = string.split(second_plist, "\n")
      assert count_exact_lines(lines, "/usr/local/wibble/wibble.txt") == 1
      assert count_exact_lines(lines, "/usr/local/wobble/wobble.txt") == 1
      Nil
    })
  Nil
}

/// simplifile.get_files is recursive; nested files in a PlistDirectory source
/// must appear in the generated plist.
pub fn gen_staging_nested_directory_test() {
  let assert Ok(_) =
    temporary.create(temporary.directory(), fn(temp_dir) {
      let #(app_dir, erlang_shipment_dir) = setup_app_fixture(temp_dir)
      let nested_dir = filepath.join(app_dir, "test/data/baz/nested")
      let assert Ok(_) = simplifile.create_directory_all(nested_dir)
      let assert Ok(_) =
        simplifile.append(filepath.join(nested_dir, "qux.txt"), "# qux")
      let cfg = config_from_text(gleam_toml_text())
      let metadata_dir = filepath.join(temp_dir, "metadata")
      let assert Ok(_) =
        packager.gen_staging(
          cfg,
          app_dir,
          metadata_dir,
          filepath.join(temp_dir, "staging"),
          default_templates_dir(),
          Error(Nil),
          erlang_shipment_dir,
        )
      let assert Ok(plist) =
        simplifile.read(filepath.join(metadata_dir, "pkg-plist"))
      assert string.contains(plist, "/usr/local/wobble/nested/qux.txt")
      assert string.contains(plist, "/usr/local/wobble/wobble.txt")
      Nil
    })
  Nil
}

/// use customized templates
pub fn gen_custom_templates_test() {
  let assert Ok(_) =
    temporary.create(temporary.directory(), fn(temp_dir) {
      let #(app_dir, erlang_shipment_dir) = setup_app_fixture(temp_dir)
      let custom_templates_dir = filepath.join(temp_dir, "templates")
      let assert Ok(_) = simplifile.create_directory_all(custom_templates_dir)
      let metadata_dir = filepath.join(temp_dir, "metadata")
      let staging_dir = filepath.join(temp_dir, "staging")
      let assert Ok(templates) =
        packager.copy_raw_templates(custom_templates_dir)
      let assert Ok(_) =
        templates
        |> list.map(simplifile.append(
          _,
          "# key1={{ pair_key1 }}\n# key2={{ pair_key2 }}\n",
        ))
        |> result.all
      let cfg = config_from_text(gleam_toml_text())
      let assert Ok(_) =
        packager.gen_staging(
          cfg,
          app_dir,
          metadata_dir,
          staging_dir,
          default_templates_dir(),
          Ok(custom_templates_dir),
          erlang_shipment_dir,
        )
      assert_expected_metadata_files(metadata_dir)
      snapshot_dir(metadata_dir, "custom_templates_")
      snapshot_dir(staging_dir, "custom_staging_files_")
      Nil
    })
  Nil
}
