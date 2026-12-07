package io.viash.runners.nextflow

import scala.io.Source
import java.io.File
import sys.process._

object NextflowTestHelper {
  /**
    * Checks if the output contains the expected string
    *
    * @param output Output string
    * @param headerKeyword Keyword to search for
    * @param fileContentMatcher Regex to match the file content
    */
  def outputFileMatchChecker(
      output: String,
      headerKeyword: String,
      fileContentMatcher: String
  ): Unit = {
    val DebugRegex = s"$headerKeyword: \\[foo, ([^\\]\n]*)\\]".r

    // note: search the whole output, nextflow does not always end `view` output with a newline
    val path = DebugRegex.findFirstMatchIn(output).map(_.group(1))

    assert(path.isDefined)

    val src = Source.fromFile(path.get)
    try {
      val step3Out = src.getLines().mkString
      assert(step3Out.matches(fileContentMatcher))
    } finally {
      src.close()
    }
  }

  /**
    * Checks if the output contains the expected string
    *
    * @param output Output string
    * @param headerKeyword Keyword to search for
    * @return Returns a tuple of the id and the arguments
    */
  def outputTupleProcessor(output: String, headerKeyword: String): Array[(String, Map[String, String])] = {
    // note: also split before each header, nextflow does not always end `view` output with a newline
    val stdOutLines = output.split("\n").flatMap(_.split(s"(?=$headerKeyword: \\[)"))

    val DebugRegex = s"$headerKeyword: \\[(.*), \\[(.*)\\]\\]".r
    val debugPrints = stdOutLines.flatMap {
      _ match {
        case DebugRegex(id, argStr) =>
          // turn argStr into Map[String, String]
          import io.circe.yaml.parser
          import io.circe.Json

          val input2 = "{" + argStr.replaceAll(":", ": ") + "}"

          val js = parser.parse(input2).toOption.get
          val js2 = js.mapObject(_.mapValues { v =>
            v match {
              case a if a.isArray =>
                Json.fromString(
                  a.asArray.get.map(_.asString.get).mkString("[", ", ", "]")
                )
              case a if a.isString => Json.fromString(a.asString.get)
              case _               => Json.fromString(v.toString)
            }
          })

          val argMap = js2.as[Map[String, String]].toOption.get

          Some((id, argMap))
        case _ => None
      }
    }

    debugPrints
  }

  trait CheckArg {
    val name: String
    def assert(id: String, args: Map[String, String]): Unit
  }

  case class MatchCheck(name: String, s: String) extends CheckArg {
    import org.scalatest.Assertions.{assert => scassert}
    def assert(id: String, args: Map[String, String]) = {
      scassert(args.contains(name), s"$id : args should contain $name")
      scassert(
        args(name).matches(s),
        s"$id : args($name): ${args(name)} should match $s"
      )
    }
  }
  case class EqualsCheck(name: String, s: String) extends CheckArg {
    import org.scalatest.Assertions.{assert => scassert}
    def assert(id: String, args: Map[String, String]) = {
      scassert(args.contains(name), s"$id : args should contain $name")
      scassert(args(name) == s, s"$id : args($name) should equal $s")
    }
  }
  
  case class NotAvailCheck(name: String) extends CheckArg {
    import org.scalatest.Assertions.{assert => scassert}
    def assert(id: String, args: Map[String, String]) = {
      scassert(!args.contains(name), s"$id : args should not contain $name")
    }
  }

  def checkDebugArgs(
      id: String,
      debugPrints: Array[(String, Map[String, String])],
      expectedValues: List[CheckArg]
  ): Unit = {
    val idDebugPrints = debugPrints.find(_._1 == id)
    assert(idDebugPrints.isDefined)
    expectedValues.foreach(_.assert(id, idDebugPrints.get._2))
  }

  /**
    * Wrapper function for running Nextflow workflows
    *
    * @param mainScript Path to the main script
    * @param args Arguments for the workflow
    * @param cwd Working directory to execute command in
    * @param entry Entrypoint for the workflow
    * @param paramsFile Params file argument (if any)
    * @param extraEnv Extra environment variables to set
    * @param quiet Whether to suppress Nextflow meta information
    * @return Returns a Tuple3 containing the exit code, stdout and stderr.
    */
  def run(
      mainScript: String,
      args: List[String],
      entry: Option[String] = None,
      paramsFile: Option[String] = None,
      extraEnv: Seq[(String, String)] = Nil,
      quiet: Boolean = false,
      cwd: File
  ): (Int, String, String) = {

    val stdOut = new StringBuilder
    val stdErr = new StringBuilder

    val command =
      "nextflow" :: 
        { if (quiet) List("-q") else Nil } ::: 
        "run" :: "." ::
        "-ansi-log" :: "false" ::
        "-main-script" :: mainScript ::
        { if (entry.isDefined) List("-entry", entry.get) else Nil } :::
        { if (paramsFile.isDefined) List("-params-file", paramsFile.get) else Nil } :::
        args
    
    // fix nextflow version to certain release
    // val extraEnv_ = extraEnv :+ ("NXF_VER" -> "22.04.5")

    val exitCode = Process(command, cwd, extraEnv*).!(
      ProcessLogger(str => stdOut ++= s"$str\n", str => stdErr ++= s"$str\n")
    )

    (exitCode, stdOut.toString, stdErr.toString)
  }

  /**
    * Checks the params json written by the 'multiple_values' test component:
    * arguments with `multiple: true` must be passed to the script as json arrays
    * of the correct type, not as a single string joined by `multiple_sep`.
    *
    * @param paramsJson Contents of the params json file
    */
  def assertMultipleValuesParams(paramsJson: String): Unit = {
    import io.circe.Json

    val json = io.circe.parser.parse(paramsJson).fold(throw _, identity)
    val par = json.hcursor.downField("par").focus.flatMap(_.asObject).get

    def arr(name: String): Vector[Json] = {
      val value = par(name)
      assert(value.exists(_.isArray), s"par.$name should be a json array, got: ${value.map(_.noSpaces)}")
      value.get.asArray.get
    }

    assert(arr("strings").map(_.asString) == Vector(Some("a"), Some("b"), Some("c")))
    assert(arr("single_string").map(_.asString) == Vector(Some("only")))
    assert(arr("integers").map(_.asNumber.flatMap(_.toInt)) == Vector(Some(1), Some(2), Some(3)))
    assert(arr("doubles").map(_.asNumber.map(_.toDouble)) == Vector(Some(1.5), Some(2.5)))
    assert(arr("booleans").map(_.asBoolean) == Vector(Some(true), Some(false)))
    assert(arr("with_default").map(_.asString) == Vector(Some("x"), Some("y")))

    // multiple input files (local and remote) should be passed as a list of staged, local paths
    val files = arr("files").map(_.asString.get)
    assert(files.length == 2, s"par.files should have 2 elements, got: $files")
    assert(files.forall(!_.contains("://")), s"par.files should contain local paths, got: $files")
    assert(files.map(java.nio.file.Paths.get(_).getFileName.toString) == Vector("lines3.txt", "NOTICE"), s"got: $files")

    // '$id' in multiple output file names should be replaced, the wildcard kept
    assert(arr("outputs").map(_.asString) == Vector(Some("foo.out_*.txt")))
  }
}
