# tars_json_codegen

一个 Dart 命令行工具：从 Tars IDL（`.tars`）生成带 `json_serializable` 兼容注解的 Dart Model。

## 特性

- 扫描目录下的 `.tars` 文件，提取 `struct` / `enum` 并生成同名 `.dart` 文件
- 只包含 `interface` / `const` 等没有 `struct` / `enum` 定义的文件不会生成输出（避免产生空文件和无用的 `part` / `import`）
- 解析 `#include` / `include`（相对路径），自动递归生成依赖的 `.tars`
- 生成 `@JsonSerializable(explicitToJson: true)`、`part '*.g.dart'`、`@JsonEnum(valueField: 'value')`（enum 生成带 `value` 字段的 enhanced enum）和必要的 `@JsonKey(defaultValue/name)`
- 默认会把“类型名”加上 module 前缀（例如 `company::Company` → `CompanyCompany`），避免跨文件同名冲突并兼容 json_serializable 的代码生成（可用 `--no-module-prefix` 关闭）
- 关闭 module 前缀后，类型保持原始名字；跨文件引用同名类型时，会优先用 `hide` 隐藏「声明了同名类型但当前文件未使用」的导入（例如 `import 'company.dart' hide Config;`），只有在同名类型都被实际使用、无法隐藏时才用模块名作为导入别名（例如 `import '../foo/foo.dart' as foo;` 并引用 `foo.Foo`）；没有同名冲突时两者都不加
- 若字段名与生成代码中用到的类型名、导入别名或基础类型（如 `String`）同名，会自动追加 `_` 后缀并用 `@JsonKey(name: ...)` 保留原 JSON 字段名，避免 Dart 作用域遮蔽导致的编译错误
- 默认会把输出文件放到以 module 命名的子目录下（可用 `--no-module-subdir` 关闭）

## 使用

### 全局安装

将工具安装到全局环境中：

```bash
dart pub global activate --source path .
```

*注：确保你的系统 `PATH` 包含 `PUB_CACHE/bin`（如 `C:\Users\<user>\AppData\Local\Pub\Cache\bin` 或 `~/.pub-cache/bin`），以便在任意目录执行 `tars_json_codegen`。*

### 运行命令

全局激活后，可以在任何 Flutter/Dart 项目中直接调用。支持三种写法：

```bash
# 方式一：目录简写，读取 <DIR>/tars_json_codegen.json
tars_json_codegen .

# 方式二：显式指定配置文件
tars_json_codegen -f tars_json_codegen.json

# 方式三：命令行直接传参
tars_json_codegen -i <relative_path> -o <output_dir> [-r <root_dir>] [-I <include_dir>]
```

`-i/--input` 只接受**相对路径**：实际输入路径 = 根目录（`-r/--root`）+ `-i`。根目录未指定时，默认为当前目录（使用配置文件时为配置文件所在目录）。`-i` 可以重复传入多个文件或目录。

**示例（基于目录）：**

```bash
tars_json_codegen ^
  -i . ^
  -r ./path/to/tars/dir ^
  -o ./lib/src/tars_json ^
  -I ./path/to/tars/dir
```

**示例（单个文件，路径相对 root）：**

```bash
tars_json_codegen ^
  -i company.tars ^
  -r ./path/to/tars/dir ^
  -o ./lib/src/tars_json
```

### 配置文件

在项目根目录放置 `tars_json_codegen.json`，之后执行 `tars_json_codegen .` 即可批量生成：

```json
{
  "root": "path/to/tars",
  "input": ["company.tars", "service"],
  "output": "lib/src/tars_json",
  "include": ["path/to/tars"],
  "recurse": true,
  "write": true,
  "modulePrefix": true,
  "moduleSubdir": true
}
```

- `root`：根目录，`input` 中的相对路径基于它解析；`root` 自身若为相对路径，则基于配置文件所在目录。缺省为配置文件所在目录。
- `input`：必填，字符串或字符串数组（也接受 `inputs`），每项为相对 `root` 的 `.tars` 文件或目录。
- `output`：必填，输出目录；相对路径基于配置文件所在目录（也接受 `outDir`）。
- `include`：额外 include 搜索目录（也接受 `includes`），相对路径基于配置文件所在目录；命令行 `-I` 会与配置合并。
- `recurse` / `write` / `modulePrefix` / `moduleSubdir`：对应同名命令行开关。

键名不区分大小写，`modulePrefix`、`module_prefix`、`module-prefix` 等价。命令行显式传入的参数优先于配置文件；一旦传入 `-i`，将完全替换配置中的 `input`。

### 生成序列化代码

生成完成后，在“使用这些 Model 的 Dart/Flutter 包”里运行 build_runner：

```bash
dart run build_runner build --delete-conflicting-outputs
```
