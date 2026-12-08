

/**
  * Generate a workflow for VDSL3 modules.
  * 
  * This function is called by the workflowFactory() function.
  * 
  * Input channel: [id, input_map]
  * Output channel: [id, output_map]
  * 
  * Internally, this workflow will convert the input channel
  * to a format which the Nextflow module will be able to handle.
  */
def vdsl3WorkflowFactory(Map args, Map meta, String rawScript) {
  def key = args["key"]
  def processObj = null

  workflow processWf {
    take: input_
    main:

    if (processObj == null) {
      processObj = _vdsl3ProcessFactory(args, meta, rawScript)
    }
    
    output_ = input_
      | map { tuple ->
        def id = tuple[0]
        def data_ = tuple[1]

        if (workflow.stubRun) {
          // add id if missing
          data_ = [id: 'stub'] + data_
        }

        // process input files separately
        def inputPaths = meta.config.allArguments
          .findAll { it.type == "file" && it.direction == "input" }
          .collect { par ->
            def val = data_.containsKey(par.plainName) ? data_[par.plainName] : []
            def inputFiles = []
            if (val == null) {
              inputFiles = []
            } else if (val instanceof List) {
              inputFiles = val
            } else if (val instanceof Path) {
              inputFiles = [ val ]
            } else {
              inputFiles = []
            }
            if (!workflow.stubRun) {
              // throw error when an input file doesn't exist
              inputFiles.each{ file -> 
                assert file.exists() :
                  "Error in module '${key}' id '${id}' argument '${par.plainName}'.\n" +
                  "  Required input file does not exist.\n" +
                  "  Path: '$file'.\n" +
                  "  Expected input file to exist"
              }
            }
            inputFiles 
          } 

        // remove input files
        def argsExclInputFiles = meta.config.allArguments
          .findAll { (it.type != "file" || it.direction != "input") && data_.containsKey(it.plainName) }
          .collectEntries { par ->
            def parName = par.plainName
            def val = data_[parName]
            // note: multiple values are kept as a list, since they are
            // passed to the script as a json array via .viash_params.json
            if (par.direction == "output" && par.type == "file") {
              def replaceIdKey = { String str ->
                str
                  .replaceAll('\\$id', id)
                  .replaceAll('\\$\\{id\\}', id)
                  .replaceAll('\\$key', key)
                  .replaceAll('\\$\\{key\\}', key)
              }
              // note: toString() only matters in stub runs, where inputs are not type-checked
              // (see _processInputValues); otherwise output file names are already strings
              val = val instanceof Collection ? val.collect{ replaceIdKey(it.toString()) } : replaceIdKey(val.toString())
            }
            [parName, val]
          }

        [ id ] + inputPaths + [ argsExclInputFiles, meta.resources_dir ]
      }
      | processObj
      | map { output ->
        def outputFiles = meta.config.allArguments
          .findAll { it.type == "file" && it.direction == "output" }
          .indexed()
          .collectEntries{ index, par ->
            def out = output[index + 1]
            // strip dummy '.exitcode' file from output (see nextflow-io/nextflow#2678)
            if (!out instanceof List || out.size() <= 1) {
              if (par.multiple) {
                out = []
              } else {
                assert !par.required :
                    "Error in module '${key}' id '${output[0]}' argument '${par.plainName}'.\n" +
                    "  Required output file is missing"
                out = null
              }
            } else if (out.size() == 2 && !par.multiple) {
              out = out[1]
            } else {
              out = out.drop(1)
            }
            [ par.plainName, out ]
          }
        
        // drop null outputs
        outputFiles.removeAll{it.value == null}

        [ output[0], outputFiles ]
      }
    emit: output_
  }

  return processWf
}

// depends on: session?
def _vdsl3ProcessFactory(Map workflowArgs, Map meta, String rawScript) {
  // autodetect process key
  def wfKey = workflowArgs["key"]
  def procKeyPrefix = "${wfKey}_process"
  def scriptMeta = nextflow.script.ScriptMeta.current()
  def existing = scriptMeta.getProcessNames().findAll{it.startsWith(procKeyPrefix)}
  def numbers = existing.collect{it.replace(procKeyPrefix, "0").toInteger()}
  def newNumber = (numbers + [-1]).max() + 1

  def procKey = newNumber == 0 ? procKeyPrefix : "$procKeyPrefix$newNumber"

  if (newNumber > 0) {
    log.warn "Key for module '${wfKey}' is duplicated.\n",
      "If you run a component multiple times in the same workflow,\n" +
      "it's recommended you set a unique key for every call,\n" +
      "for example: ${wfKey}.run(key: \"foo\")."
  }

  // subset directives and convert to list of tuples
  def drctv = workflowArgs.directives

  // TODO: unit test the two commands below
  // convert publish array into tags
  def valueToStr = { val ->
    // ignore closures
    if (val instanceof CharSequence) {
      if (!val.matches('^[{].*[}]$')) {
        '"' + val + '"'
      } else {
        val
      }
    } else if (val instanceof List) {
      "[" + val.collect{valueToStr(it)}.join(", ") + "]"
    } else if (val instanceof Map) {
      "[" + val.collect{k, v -> k + ": " + valueToStr(v)}.join(", ") + "]"
    } else {
      val.inspect()
    }
  }

  // multiple entries allowed: label, publishdir, secret
  def drctvStrs = drctv.collect { key, value ->
    if (key in ["label", "publishDir", "secret"]) {
      value.collect{ val ->
        if (val instanceof Map) {
          "\n$key " + val.collect{ k, v -> k + ": " + valueToStr(v) }.join(", ")
        } else if (val == null) {
          ""
        } else {
          "\n$key " + valueToStr(val)
        }
      }.join()
    } else if (value instanceof Map) {
      "\n$key " + value.collect{ k, v -> k + ": " + valueToStr(v) }.join(", ")
    } else {
      "\n$key " + valueToStr(value)
    }
  }.join()

  def inputPaths = meta.config.allArguments
    .findAll { it.type == "file" && it.direction == "input" }
    .collect { ', path(viash_par_' + it.plainName + ', stageAs: "_viash_par/' + it.plainName + '_?/*")' }
    .join()

  def outputPaths = meta.config.allArguments
    .findAll { it.type == "file" && it.direction == "output" }
    .collect { par ->
      // insert dummy into every output (see nextflow-io/nextflow#2678)
      if (!par.multiple) {
        ', path{[".exitcode", args.' + par.plainName + ']}'
      } else {
        ', path{[".exitcode"] + args.' + par.plainName + '}'
      }
    }
    .join()

  // TODO: move this functionality somewhere else?
  if (workflowArgs.auto.transcript) {
    outputPaths = outputPaths + ', path{[".exitcode", ".command*"]}'
  } else {
    outputPaths = outputPaths + ', path{[".exitcode"]}'
  }

  // create dirs for output files (based on BashWrapper.createParentFiles)
  def createParentStr = meta.config.allArguments
    .findAll { par -> par.type == "file" && par.direction == "output" && par.create_parent }
    .collect { par -> 
      def asList = "(args[\"${par.plainName}\"] instanceof List ? args[\"${par.plainName}\"] : [args[\"${par.plainName}\"]])"
      "\${ args.containsKey(\"${par.plainName}\") ? \"mkdir_parent \" + ${asList}.collect{ \"'\" + escapeText(it) + \"'\" }.join(\" \") : \"\" }"
    }
    .join("\n")

  // construct input file additions to viashPar (convert Path objects to strings, keep lists as arrays)
  def inputFileAdditions = meta.config.allArguments
    .findAll { par -> par.type == "file" && par.direction.toLowerCase() == "input" }
    .collect { par ->
      def varName = "viash_par_${par.plainName}"
      // Convert Path objects to strings, keep lists as arrays
      "\n  |if (!${varName}.empty) { viashPar[\"${par.plainName}\"] = ${varName} instanceof List ? ${varName}.collect{it.toString()} : ${varName}.toString() }"
    }

  // all argument names, so that unset arguments end up as null in par
  // (consistent with the executable runner)
  def allParNames = meta.config.allArguments
    .collect { par -> "\"${par.plainName}\"" }
    .join(", ")

  // NOTE: if using docker, use /tmp instead of tmpDir!
  def tmpDir = java.nio.file.Paths.get(
    System.getenv('NXF_TEMP') ?: 
    System.getenv('VIASH_TEMP') ?: 
    System.getenv('VIASH_TMPDIR') ?: 
    System.getenv('VIASH_TEMPDIR') ?: 
    System.getenv('VIASH_TMP') ?: 
    System.getenv('TEMP') ?: 
    System.getenv('TMPDIR') ?: 
    System.getenv('TEMPDIR') ?:
    System.getenv('TMP') ?: 
    '/tmp'
  ).toAbsolutePath()

  // construct stub
  def stub = meta.config.allArguments
    .findAll { it.type == "file" && it.direction == "output" }
    .collect { par -> 
      // note: toString() is needed since inputs are not type-checked in stub runs (see _processInputValues)
      def asList = "(args[\"${par.plainName}\"] instanceof List ? args[\"${par.plainName}\"] : [args[\"${par.plainName}\"]])"
      "\${ args.containsKey(\"${par.plainName}\") ? ${asList}.collect{ \"touch2 \\\"\" + it.toString().replace(\"_*\", \"_0\") + \"\\\"\" }.join(\"\\n\") : \"\" }"
    }
    .join("\n")

  // escape script
  // every line needs to be prefixed with '|' before being spliced into the
  // stripMargin() template below, otherwise stripMargin() will scan the
  // script's own lines for a leading '|' (e.g. a line starting with "||")
  // and mangle them.
  def escapedScript = rawScript.replace('\\', '\\\\').replace('$', '\\$').replace('"""', '\\"\\"\\"')
    .replace("\n", "\n|")

  // publishdir assert
  def assertStr = (workflowArgs.auto.publish == true) || workflowArgs.auto.transcript ? 
    """\nassert task.publishDir.size() > 0: "if auto.publish is true, params.publish_dir needs to be defined.\\n  Example: --publish_dir './output/'" """ :
    ""

  // generate process string
  def procStr = 
  """nextflow.enable.dsl=2
  |
  |import groovy.json.JsonOutput
  |def escapeText = { s -> s.toString().replaceAll("'", "'\\\"'\\\"'") }
  |process $procKey {$drctvStrs
  |input:
  |  tuple val(id)$inputPaths, val(args), path(resourcesDir, stageAs: ".viash_meta_resources")
  |output:
  |  tuple val("\$id")$outputPaths, optional: true
  |stub:
  |\"\"\"
  |touch2() { mkdir -p "\\\$(dirname "\\\$1")" && touch "\\\$1" ; }
  |$stub
  |\"\"\"
  |script:$assertStr
  |// Construct meta map
  |// start from the meta keys that may not be set (see BashWrapper.metaArgs) so that they end up as null
  |def viashMeta = [
  |  "executable", "cpus",
  |  "memory_b", "memory_kb", "memory_mb", "memory_gb", "memory_tb", "memory_pb",
  |  "memory_kib", "memory_mib", "memory_gib", "memory_tib", "memory_pib"
  |].collectEntries{ [it, null] } + [
  |  "resources_dir": "\${resourcesDir}",
  |  "temp_dir": "${['docker', 'podman', 'charliecloud'].any{ it == workflow.containerEngine } ? '/tmp' : tmpDir}",
  |  "name": "${meta.config.name}",
  |  "config": "\${resourcesDir}/.config.vsh.yaml"
  |]
  |if (task.cpus) { viashMeta["cpus"] = task.cpus }
  |if (task.memory?.bytes != null) {
  |  def memB = task.memory.bytes
  |  viashMeta["memory_b"] = memB
  |  viashMeta["memory_kb"] = (long)((memB + 999) / 1000)
  |  viashMeta["memory_mb"] = (long)((viashMeta["memory_kb"] + 999) / 1000)
  |  viashMeta["memory_gb"] = (long)((viashMeta["memory_mb"] + 999) / 1000)
  |  viashMeta["memory_tb"] = (long)((viashMeta["memory_gb"] + 999) / 1000)
  |  viashMeta["memory_pb"] = (long)((viashMeta["memory_tb"] + 999) / 1000)
  |  viashMeta["memory_kib"] = (long)((memB + 1023) / 1024)
  |  viashMeta["memory_mib"] = (long)((viashMeta["memory_kib"] + 1023) / 1024)
  |  viashMeta["memory_gib"] = (long)((viashMeta["memory_mib"] + 1023) / 1024)
  |  viashMeta["memory_tib"] = (long)((viashMeta["memory_gib"] + 1023) / 1024)
  |  viashMeta["memory_pib"] = (long)((viashMeta["memory_tib"] + 1023) / 1024)
  |}
  |// Define args
  |def viashPar = [${allParNames}].collectEntries{ [it, null] } + args${inputFileAdditions.join()}
  |
  |// Construct full params object
  |def viashParams = [
  |  "par": viashPar,
  |  "meta": viashMeta,
  |  "dep": [:]
  |]
  |def paramsJson = JsonOutput.prettyPrint(JsonOutput.toJson(viashParams))
  |\"\"\"
  |# create output dirs if need be
  |function mkdir_parent {
  |  for file in "\\\$@"; do 
  |    mkdir -p "\\\$(dirname "\\\$file")"
  |  done
  |}
  |$createParentStr
  |
  |# Write params.json file
  |cat > .viash_params.json << 'VIASH_PARAMS_JSON'
  |\$paramsJson
  |VIASH_PARAMS_JSON
  |export VIASH_WORK_PARAMS=".viash_params.json"
  |
  |# Also export VIASH_META_TEMP_DIR for backwards compatibility
  |export VIASH_META_TEMP_DIR="${['docker', 'podman', 'charliecloud'].any{ it == workflow.containerEngine } ? '/tmp' : tmpDir}"
  |export VIASH_TEMP="\\\$VIASH_META_TEMP_DIR"
  |export TEMP_DIR="\\\$VIASH_META_TEMP_DIR"
  |
  |# process script
  |${escapedScript}
  |\"\"\"
  |}
  |""".stripMargin()

  // TODO: print on debug
  // if (workflowArgs.debug == true) {
  //   println("######################\n$procStr\n######################")
  // }

  // write process to temp file
  def tempFile = java.nio.file.Files.createTempFile("viash-process-${procKey}-", ".nf")
  addShutdownHook { java.nio.file.Files.deleteIfExists(tempFile) }
  tempFile.text = procStr

  // create process from temp file
  def binding = new nextflow.script.ScriptBinding([:])
  def session = nextflow.Nextflow.getSession()
  def parser = _getScriptLoader(session)
    .setModule(true)
    .setBinding(binding)
  def moduleScript = parser.runScript(tempFile)
    .getScript()

  // register module in meta
  def module = new nextflow.script.IncludeDef.Module(name: procKey)
  scriptMeta.addModule(moduleScript, module.name, module.alias)

  // retrieve and return process from meta
  return scriptMeta.getProcess(procKey)
}

// use Reflection to get a ScriptParser / ScriptLoader
//   <25.02.0-edge: new nextflow.script.ScriptParser(session)
//   >=25.02.0-edge: nextflow.script.ScriptLoaderFactory.create(session)
def _getScriptLoader(nextflow.Session session) {
  // try using the old method
  try {
    Class<?> scriptParserClass = Class.forName('nextflow.script.ScriptParser')
    return scriptParserClass.getDeclaredConstructor(nextflow.Session).newInstance(session)
  } catch (ClassNotFoundException e) {
    // else try with the new method
    try {
      Class<?> scriptLoaderFactoryClass = Class.forName('nextflow.script.ScriptLoaderFactory')
      def createMethod = scriptLoaderFactoryClass.getDeclaredMethod('create', nextflow.Session)
      return createMethod.invoke(null, session) // null because create is static
    } catch (ClassNotFoundException | NoSuchMethodException | IllegalAccessException | java.lang.reflect.InvocationTargetException e2) {
      // Handle the case where neither class is found
      throw new Exception("Neither nextflow.script.ScriptParser nor nextflow.script.ScriptLoaderFactory could be found. Is this a compatible Nextflow version?", e2)
    }
  }
}
