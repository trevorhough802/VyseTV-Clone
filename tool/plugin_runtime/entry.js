// Globals and modules that Nuvio/VyseTV-style provider plugins expect.
// QuickJS has Promise/async but no URL, atob, Buffer or HTML parsing.
// fetch, setTimeout and console are bridged to Dart by plugin_runtime.dart.
import 'core-js/actual/url';
import 'core-js/actual/url-search-params';
import 'core-js/actual/structured-clone';
import { encode as b64encode, decode as b64decode } from 'base-64';
import { Buffer } from 'buffer';
import cheerio from 'cheerio-without-node-native';
import CryptoJS from 'crypto-js';

const g = globalThis;
g.atob = g.atob || b64decode;
g.btoa = g.btoa || b64encode;
g.Buffer = g.Buffer || Buffer;
g.window = g.window || g;
g.self = g.self || g;
g.global = g.global || g;

const modules = {
  'cheerio-without-node-native': cheerio,
  'react-native-cheerio': cheerio,
  cheerio: cheerio,
  'crypto-js': CryptoJS,
  buffer: { Buffer },
};

g.__cvModules = modules;
g.require = function (name) {
  if (name in modules) return modules[name];
  throw new Error('Module not available in Cinevora: ' + name);
};
