<?php
/** Adminer - Compact database management
* @link https://www.adminer.org/
* @author Jakub Vrana, https://www.vrana.cz/
* @copyright 2007 Jakub Vrana
* @license https://www.apache.org/licenses/LICENSE-2.0 Apache License, Version 2.0
* @license https://www.gnu.org/licenses/gpl-2.0.html GNU General Public License, version 2 (one or other)
* @version 6.3.3
*/namespace
Adminer;if(isset($_GET["status"]))$_GET["variables"]=$_GET["status"];if(isset($_GET["import"]))$_GET["sql"]=$_GET["import"];const
VERSION="6.3.3";error_reporting(24575);set_error_handler(function($Bd,$Fd){return!!preg_match('~^Undefined (array key|offset|index)~',$Fd);},E_WARNING|E_NOTICE);if(!preg_match('~^(unsafe_raw)?$~',ini_get("filter.default"))||ini_get("filter.default_flags")){foreach(['_GET','_POST','_COOKIE','_SERVER']as$X){$Yn=filter_input_array(constant("INPUT$X"),FILTER_UNSAFE_RAW);if($Yn)$$X=$Yn;}}$_COOKIE=array_filter($_COOKIE,'is_scalar');if(function_exists("mb_internal_encoding"))mb_internal_encoding("8bit");function
connection($h=null){return($h?:Db::$instance);}function
adminer(){return
Adminer::$instance;}function
driver(){return
Driver::$instance;}function
connect(){$mc=adminer()->credentials();$I=Driver::connect($mc[0],$mc[1],$mc[2]);return(is_object($I)?$I:null);}function
idf_unescape($u){if(!preg_match('~^[`\'"[]~',$u))return$u;$Dg=substr($u,-1);return
str_replace($Dg.$Dg,$Dg,substr($u,1,-1));}function
q($Q){return
connection()->quote($Q);}function
idx($Ea,$x,$l=null){return($Ea&&array_key_exists($x,$Ea)?$Ea[$x]:$l);}function
number($X){return
preg_replace('~[^0-9]+~','',$X);}function
int_type(){return'(tiny|small|medium|big)?int(eger|\d)?';}function
number_type(){return'(^('.int_type().'|decimal|numeric|number|real|(binary_|half_|scaled_)?float\d?|(binary_)?double( precision)?|(small)?money)$)';}function
text_type(){return'char|text'.(JUSH=="sql"?'|enum|set':'');}function
geometry_type(){return'^(geom|(multi)?(point|linestring|polygon))[a-z]*$';}function
is_user_type($U){return
in_array($U,idx(driver()->structuredTypes(),'User types',[]));}function
full_type_sql(array$n){$U=$n["type"];return(is_user_type($U)?idf_escape($U).substr($n["full_type"],strlen($U)):$n["full_type"]);}function
is_searchable(array$n,array$X){if(!isset($n["privileges"]["where"]))return
false;if(preg_match('~NULL$~',$X["op"]))return
true;$U=$n["type"];$pl=$X["val"];$Xa='binary$|bytea|raw|image|bfile|^vector$'.(JUSH=="mssql"?'|^timestamp$':'|^bit').(JUSH=="oracle"?'|^blob|^long|rowid':'');if(preg_match("~$Xa~",$U))return
false;if(JUSH=="pgsql"&&!preg_match('~'.text_type().'~',$U)){$ni="CAST(NULL AS $U)";if(driver()->convertSearch($ni,$X,$n)==$ni){if($X["op"]=="SQL")return
false;static$rl=[];$G="SELECT ".adminer()->selectSearchCondition($ni,$X["op"]?:"IN",$pl);if(!isset($rl[$G]))$rl[$G]=!!connection()->query($G);return$rl[$G];}}if(preg_match(number_type(),$U)){$pi='-?\d+(\.\d+)?';$Ih='';if(preg_match('~IN$~',$X["op"])){$pl=preg_replace('~^\s*\(\s*(.*?)\s*\)\s*$~s','\1',$pl);$Ih="( *, *$pi)*";}elseif($X["op"]=="BETWEEN")$Ih="\\s+AND\\s+$pi";return
preg_match('~^'.$pi.$Ih.'$~i',$pl);}if(preg_match('~^(small)?date|^timestamp~',$U))return
preg_match('~^\d+-\d+-\d+~',$pl);if(preg_match('~^time~',$U))return
preg_match('~^\d+:\d+~',$pl);if(preg_match('~^bool~',$U)||(JUSH=="mssql"&&$U=="bit"))return
preg_match('~^(t|f|true|false|[01])$~i',$pl);return
true;}function
bracket_escape($u,$Qa=false){static$_n=[':'=>':1',']'=>':2','['=>':3','"'=>':4','='=>':5'];return
strtr($u,($Qa?array_flip($_n):$_n));}function
url_escape($Q){static$_n=[];if(!$_n){$_n=[' '=>'+'];foreach(str_split("\"'<>#%&+=?".ini_get("arg_separator.input"))as$pb)$_n[$pb]=sprintf('%%%02X',ord($pb));for($s=0;$s<256;$s++){if($s<32||$s>126)$_n[chr($s)]=sprintf('%%%02X',$s);}}return
strtr((string)$Q,$_n);}function
min_version($_o,$Zg="",$h=null){$h=connection($h);$Ol=$h->server_info;if($Zg&&preg_match('~([\d.]+)-MariaDB~',$Ol,$A)){$Ol=$A[1];$_o=$Zg;}return$_o&&version_compare($Ol,$_o)>=0;}function
charset(Db$g){return(min_version("5.5.3",0,$g)?"utf8mb4":"utf8");}function
ini_set($Pi,$Y){return(function_exists('ini_set')?\ini_set($Pi,$Y):false);}function
ini_bool($Rf){$X=ini_get($Rf);return(preg_match('~^(on|true|yes)$~i',$X)||(int)$X);}function
ini_bytes($Rf){$X=ini_get($Rf);switch(strtolower(substr($X,-1))){case'g':$X=(int)$X*1024;case'm':$X=(int)$X*1024;case'k':$X=(int)$X*1024;}return$X;}function
max_input_vars($J,$hj){$dh=(int)ini_get("max_input_vars");return($dh?(int)floor(($dh-$hj)/$J):0);}function
max_input_vars_error(){$Rf="max_input_vars";return
sprintf('Maximum number of allowed fields exceeded. Please increase %s.',"<b>$Rf = ".ini_get($Rf)."</b>");}function
sid(){static$I;if($I===null)$I=(SID&&!($_COOKIE&&ini_bool("session.use_cookies")));return$I;}function
set_password($zo,$N,$V,$E){if(is_string($E)&&!$_COOKIE["adminer_key"]){$rj=session_get_cookie_params();$_COOKIE["adminer_key"]=rand_string();cookie("adminer_key",$_COOKIE["adminer_key"],$rj["lifetime"]);}$_SESSION["pwds"][$zo][$N][$V]=(is_string($E)?[encrypt_string($E,$_COOKIE["adminer_key"])]:$E);}function
get_password(){$I=get_session("pwds");if(is_array($I))$I=($_COOKIE["adminer_key"]?decrypt_string($I[0],$_COOKIE["adminer_key"]):false);return$I;}function
get_val($G,$n=0,$Ub=null){$Ub=connection($Ub);$H=$Ub->query($G);if(!is_object($H))return
false;$J=$H->fetch_row();return($J?$J[$n]:false);}function
get_vals($G,$d=0){$I=[];$H=connection()->query($G);if(is_object($H)){while($J=$H->fetch_row())$I[]=$J[$d];}return$I;}function
get_key_vals($G,$h=null,$Sl=true){$h=connection($h);$I=[];$H=$h->query($G);if(is_object($H)){while($J=$H->fetch_row()){if($Sl)$I[$J[0]]=$J[1];else$I[]=$J[0];}}return$I;}function
get_rows($G,$h=null,$m="<p class='error'>"){$Ub=connection($h);$I=[];$H=$Ub->query($G);if(is_object($H)){while($J=$H->fetch_assoc())$I[]=$J;}elseif(!$H&&!$h&&$m&&(defined('Adminer\PAGE_HEADER')||$m=="-- "))echo$m.adminer()->error()."\n";return$I;}function
unique_array($J,array$w){foreach($w
as$v){if(preg_match("~^(PRIMARY|UNIQUE)$~",$v["type"])&&!$v["partial"]&&!$v["invalid"]){$I=[];foreach($v["columns"]as$x){if(!isset($J[$x]))continue
2;$I[$x]=$J[$x];}return$I;}}}function
where_function($He,$d,array$n){if($He=="md5")return
driver()->md5($d,$n)?:$d;return(in_array($He,driver()->functions)||in_array($He,driver()->grouping)?apply_sql_function($He,$d):$d);}function
where(array$Z,array$o=[]){$I=[];foreach((array)$Z["where"]as$x=>$X){$x=bracket_escape($x,true);$d=idf_escape($x);$n=idx($o,$x,[]);$ee=$n["type"];$eg=$n&&(is_blob($n)||preg_match('~binary~',$ee));$I[]=$d.($eg&&!is_utf8($X)?" = ".driver()->quoteBinary($X):(JUSH=="sql"&&$ee=="json"?" = CAST(".q($X)." AS JSON)":(JUSH=="pgsql"&&preg_match('~^jsonb?$~',$n["full_type"])?"::jsonb = ".q($X)."::jsonb":(JUSH=="pgsql"&&preg_match('~\.~',$ee)?"::text = ".q($X):(JUSH=="sql"&&is_numeric($X)&&preg_match('~\.~',$X)?" LIKE ".q($X):(JUSH=="mssql"&&!preg_match('~datetime|^timestamp$~',$ee)?" LIKE ".q(preg_replace('~[_%[]~','[\0]',$X)):" = ".unconvert_field($n,q($X))))))));if(JUSH=="sql"&&preg_match('~char|text~',$ee)&&preg_match("~[^ -@]~",$X))$I[]="$d = ".q($X)." COLLATE ".charset(connection())."_bin";}foreach((array)$Z["null"]as$x)$I[]=idf_escape($x)." IS NULL";foreach((array)$Z["col"]as$s=>$Fb){$X=idx($Z["val"],$s);$I[]=where_function(idx($Z["fun"],$s),idf_escape($Fb),idx($o,$Fb,[])).($X!==null?" = ".q($X):" IS NULL");}return
implode(" AND ",$I);}function
where_columns(array$o){$I=[];foreach((array)$_GET["null"]as$x)$I[$x]=true;foreach(array_keys((array)$_GET["where"])as$x)$I[bracket_escape($x,true)]=true;foreach((array)$_GET["col"]as$Fb)$I[$Fb]=true;return
array_intersect_key($I,$o);}function
where_check($X,array$o=[]){parse_str($X,$sb);return
where($sb,$o);}function
where_link($s,$d,$Y,$Mi="="){$Ji=($Y!==null?$Mi:"IS NULL");return"&where[$s][col]=".url_escape($d).($Ji!=first(adminer()->operators())?"&where[$s][op]=".url_escape($Ji):"")."&where[$s][val]=".url_escape($Y);}function
convert_fields(array$e,array$o,array$M=[]){$I="";foreach($e
as$x=>$X){if($M&&!in_array(idf_escape($x),$M))continue;$Fa=convert_field($o[$x]);if($Fa)$I
.=", $Fa AS ".idf_escape($x);}return$I;}function
cookie_path(){return
strtr(preg_replace('~\?.*~','',$_SERVER["REQUEST_URI"]),[";"=>"%3B",","=>"%2C"]);}function
cookie($B,$Y,$Ng=2592000){header("Set-Cookie: $B=".rawurlencode($Y).($Ng?"; expires=".gmdate("D, d M Y H:i:s",time()+$Ng)." GMT":"")."; path=".cookie_path().(HTTPS?"; secure":"").($B=="adminer_import"?"":"; HttpOnly")."; SameSite=lax",false);}function
php_error_text($m){return(ini_bool("html_errors")?html_entity_decode(strip_tags($m)):$m);}function
php_errors($jb){$Ed=[];set_error_handler(function($Bd,$m)use(&$Ed){$Ed[]=preg_replace('~^\w+\([^)]*\)( \[[^]]*])?:\s*~','',php_error_text($m));return
true;},E_WARNING|E_NOTICE);$jb();restore_error_handler();return$Ed;}function
get_url($ho,$dc){$Ed=php_errors(function()use($ho,$dc,&$I,&$hf){$http_response_header=null;$I=file_get_contents($ho,false,$dc);$hf=(function_exists('http_get_last_response_headers')?http_get_last_response_headers():$http_response_header);});return[$I,(preg_match('~^HTTP/[\d.]+ (\d+)~',idx($hf,0,''),$A)?$A[1]:''),(array)$hf,($I===false?implode("\n",$Ed):''),];}function
json_decode_exact($mg){$mg=str_replace(['\\\\','\\"'],['\\u005c','\\u0022'],$mg);$mg=preg_replace('~"(\\\\u0001[^"]*+")|"[^"]*+"(*SKIP)(*FAIL)~','"\\\\u0001$1',$mg);return
json_decode(preg_replace('~"[^"]*+"(*SKIP)(*FAIL)|-?\d[-+.\deE]*+~','"\\\\u0001$0"',$mg));}function
json_scalar($X){return(is_string($X)&&substr($X,0,1)=="\1"?substr($X,1):$X);}function
json_encode_exact($X,$qe=0){$mg=str_replace(['\\\\','\\"'],["\2","\3"],json_encode($X,$qe));$mg=preg_replace('~"\\\\u0001(-?\d[^"\\\\]*)"|(")\\\\u0001(\\\\u0001[^"]*+")|"[^"]*+"(*SKIP)(*FAIL)~','$1$2$3',$mg);return
str_replace(["\2","\3"],['\\\\','\\"'],$mg);}function
get_settings($hc){parse_str($_COOKIE[$hc],$Tl);return$Tl;}function
get_setting($x,$hc="adminer_settings",$l=null){return
idx(get_settings($hc),$x,$l);}function
save_settings(array$Tl,$hc="adminer_settings"){$Y=http_build_query($Tl+get_settings($hc));cookie($hc,$Y);$_COOKIE[$hc]=$Y;}function
restart_session(){if(!ini_bool("session.use_cookies")&&session_status()==PHP_SESSION_NONE)session_start();}function
stop_session($te=false){$ko=ini_bool("session.use_cookies");if(!$ko||$te){session_write_close();if($ko&&ini_set("session.use_cookies",'0')===false)session_start();}}function&get_session($x){return$_SESSION[$x][DRIVER][SERVER][$_GET["username"]];}function
set_session($x,$X){$_SESSION[$x][DRIVER][SERVER][$_GET["username"]]=$X;}function
auth_url($zo,$N,$V,$k=null){$go=remove_from_uri(implode("|",array_keys(SqlDriver::$drivers))."|username|ext|".($k!==null?"db|":"").($zo=='mssql'||$zo=='pgsql'?"":"ns|").session_name());preg_match('~([^?]*)\??(.*)~',$go,$A);return"$A[1]?".(sid()?SID."&":"").($_GET["ext"]?"ext=".url_escape($_GET["ext"])."&":"").($zo!="server"||$N!=""?url_escape($zo)."=".url_escape($N)."&":"")."username=".url_escape($V).($k!=""?"&db=".url_escape($k):"").($A[2]?"&$A[2]":"");}function
is_ajax(){return($_SERVER["HTTP_X_REQUESTED_WITH"]=="XMLHttpRequest");}function
redirect($Vg,$th=null,$P=303){if($th!==null){restart_session();$_SESSION["messages"][preg_replace('~^[^?]*~','',($Vg!==null?$Vg:$_SERVER["REQUEST_URI"]))][]=$th;}if($Vg!==null){if($Vg=="")$Vg=".";header("Location: $Vg",true,$P);exit;}}function
query_redirect($G,$Vg,$th,$Bk=true,$Md=true,$Xd=false,$mn=""){if($Md){$tm=microtime(true);$Xd=!connection()->query($G);$mn=format_time($tm);}$im=($G?adminer()->messageQuery($G,$mn,$Xd):"");if($Xd){adminer()->error
.=adminer()->error().$im.script("messagesPrint();")."<br>";return
false;}if($Bk)redirect($Vg,$th.$im);return
true;}class
Queries{static$queries=[];static$start=0;}function
remember_query($G){if(!Queries::$start)Queries::$start=microtime(true);Queries::$queries[]=(driver()->delimiter!=';'?$G:(preg_match('~;$~',$G)?"DELIMITER ;;\n$G;\nDELIMITER ":$G).";");}function
queries($G){remember_query($G);return
connection()->query($G);}function
apply_queries($G,array$T,$Gd='Adminer\table'){foreach($T
as$R){if(!queries("$G ".$Gd($R)))return
false;}return
true;}function
queries_redirect($Vg,$th,$Bk){$sk=implode("\n",Queries::$queries);$mn=format_time(Queries::$start);return
query_redirect($sk,$Vg,$th,$Bk,false,!$Bk,$mn);}function
format_time($tm){return
sprintf('%.3f s',max(0,microtime(true)-$tm));}function
relative_uri($go=''){return
preg_replace_callback('~^[^?]*~',function($A){return
str_replace(":","%3A",$A[0]);},preg_replace('~^[^?]*/([^?]*)~','\1',($go?:$_SERVER["REQUEST_URI"])));}function
remove_from_uri($pj=""){return
substr(preg_replace("~(?<=[?&])($pj".(SID?"":"|".session_name()).")=[^&]*&~",'',relative_uri()."&"),0,-1);}function
get_files($B,$Ac=false){$ge=$_FILES[$B];if(!$ge)return
null;foreach($ge
as$x=>$X)$ge[$x]=(array)$X;$I=[];foreach($ge["error"]as$x=>$m){if($m)return$m;$p=$ge["name"][$x];$un=$ge["tmp_name"][$x];$bc=file_get_contents($Ac&&preg_match('~\.gz$~',$p)?"compress.zlib://$un":$un);if($Ac){$tm=substr($bc,0,3);if(function_exists("iconv")&&preg_match("~^\xFE\xFF|^\xFF\xFE~",$tm))$bc=iconv("utf-16","utf-8",$bc);elseif($tm=="\xEF\xBB\xBF")$bc=substr($bc,3);}$I[]=[$p,$bc];}return$I;}function
get_file($x,$Ac=false,$Ic=""){$je=get_files($x,$Ac);if(!is_array($je))return$je;$I='';foreach($je
as$ge){$bc=$ge[1];$I
.=$bc;if($Ic)$I
.=(preg_match("($Ic\\s*\$)",$bc)?"":$Ic)."\n\n";}return$I;}function
upload_error($m){$lh=($m==UPLOAD_ERR_INI_SIZE?ini_get("upload_max_filesize"):0);return($m?'Unable to upload a file.'.($lh?" ".sprintf('Maximum allowed file size is %sB.',$lh):""):'File does not exist.');}function
is_utf8($X){return(preg_match('~~u',$X)&&!preg_match('~[\0-\x8\xB\xC\xE-\x1F]~',$X));}function
utf8_length($X){return
strlen(preg_replace('~[\x80-\xBF]~','',$X));}function
format_number($X){preg_match('~^#+([^#0]+)(?:(#+)\1)?(#*0)$~u','#,##0',$A);$Xl=strlen($A[3]);$I=number_format($X,0,".","");$I=preg_replace('~\B(?=(\d{'.(strlen($A[2])?:$Xl).'})*\d{'.$Xl.'}$)~',$A[1],$I);return
strtr($I,preg_split('~~u','0123456789',-1,PREG_SPLIT_NO_EMPTY));}function
format_status(array$S,$x){$X=idx($S,$x,'?');if(!is_numeric($X))return
h($X);if($X<0)return'?';$Aa=($x=="Rows"&&(JUSH=="sqlite"||$S["Engine"]==(JUSH=="pgsql"?"table":"InnoDB")));$X=in_array($x,["Data_length","Index_length","Data_free"])?adminer()->formatSizeValue($X):format_number($X);return($Aa?"~ ":"").$X;}function
friendly_url($X){return
preg_replace('~\W~i','-',$X);}function
table_status1($R,$Yd=false){$I=table_status($R,$Yd);return($I?reset($I):["Name"=>$R]);}function
column_foreign_keys($R){$I=[];foreach(adminer()->foreignKeys($R)as$q){foreach($q["source"]as$X)$I[$X][]=$q;}return$I;}function
fields_from_edit(){$I=[];foreach((array)$_POST["field_keys"]as$x=>$X){if($X!=""){$X=bracket_escape($X);$_POST["function"][$X]=$_POST["field_funs"][$x];$_POST["fields"][$X]=$_POST["field_vals"][$x];}}foreach((array)$_POST["fields"]as$x=>$X){$B=bracket_escape($x,true);$I[$B]=["field"=>$B,"full_type"=>"","type"=>"","privileges"=>["insert"=>1,"update"=>1,"where"=>1,"order"=>1],"null"=>true,"auto_increment"=>($B==driver()->primary),];}return$I;}function
dump_headers($wf,$Mh=false){$I=adminer()->dumpHeaders($wf,$Mh);$jj=$_POST["output"];if($jj!="text"||$I=="tar"){$Qb=($jj!="text"&&$jj!="file"&&preg_match('~^[0-9a-z]+$~',$jj)?".$jj":"");header("Content-Disposition: attachment; filename=".adminer()->dumpFilename($wf).".$I$Qb");}session_write_close();if(!ob_get_level())ob_start(null,4096);ob_flush();flush();return$I;}function
dump_csv(array$J){$Ln=$_POST["format"]=="tsv";foreach($J
as$x=>$X){if(preg_match('~["\n]|^0[^.]|\.\d*0$|'.($Ln?'\t':'[,;]|^$').'~',$X))$J[$x]='"'.str_replace('"','""',$X).'"';}echo
implode(($_POST["format"]=="csv"?",":($Ln?"\t":";")),$J)."\r\n";}function
parse_csv($pc,$Cl){$I=[];preg_match_all('~(?>"[^"]*"|[^"\r\n]+)+~',$pc,$bh);foreach($bh[0]as$J){preg_match_all("~((?>\"[^\"]*\")+|[^$Cl]*)$Cl~",$J.$Cl,$ch);$I[]=$ch[1];}return$I;}function
csv_value($X){return(preg_match('~^".*"$~s',$X)?idf_unescape($X):$X);}function
apply_sql_function($r,$d){return($r?($r=="unixepoch"?"DATETIME($d, '$r')":($r=="count distinct"?"COUNT(DISTINCT ":strtoupper("$r("))."$d)"):$d);}function
get_temp_dir(){return
ini_get("upload_tmp_dir")?:sys_get_temp_dir();}function
file_open_lock($p){if(is_link($p))return;$_e=@fopen($p,"c+");if(!$_e)return;@chmod($p,0660);if(!flock($_e,LOCK_EX)){fclose($_e);return;}return$_e;}function
file_write_unlock($_e,$tc){rewind($_e);fwrite($_e,$tc);ftruncate($_e,strlen($tc));file_unlock($_e);}function
file_unlock($_e){flock($_e,LOCK_UN);fclose($_e);}function
first(array$Ea){return
reset($Ea);}function
password_file($i){$p=get_temp_dir()."/adminer.key";if(!$i&&!file_exists($p))return'';$_e=file_open_lock($p);if(!$_e)return'';$I=stream_get_contents($_e);if(!$I){$I=rand_string();file_write_unlock($_e,$I);}else
file_unlock($_e);return$I;}function
rand_string(){return(function_exists('random_bytes')?bin2hex(random_bytes(16)):md5(uniqid(strval(mt_rand()),true)));}function
select_value($X,$_,array$n,$kn,array$Kj=[]){if(is_array($X)){$I="";if(array_filter($X,'is_array')==array_values($X)){$sg=[];foreach($X
as$W)$sg+=array_fill_keys(array_keys($W),null);foreach(array_keys($sg)as$pg)$I
.="<th>".h($pg);foreach($X
as$W){$I
.="<tr>";foreach(array_merge($sg,$W)as$so)$I
.="<td>".select_value($so,$_,$n,$kn,$Kj);}}else{foreach($X
as$pg=>$W)$I
.="<tr>".($X!=array_values($X)?"<th>".h($pg):"")."<td>".select_value($W,$_,$n,$kn,$Kj);}return"<table>$I</table>";}if(!$_)$_=adminer()->selectLink($X,$n);if($_===null){if(is_mail($X))$_="mailto:$X";if(is_url($X))$_=$X;}$X=driver()->value($X,$n);$I=adminer()->editVal($X,$n);if($I!==null){if(!is_utf8($I))$I="\0";elseif($kn!=""&&is_shortable($n))$I=shorten_utf8($I,max(0,+$kn),"",$Kj);else$I=highlight_matches($I,$Kj);}return
adminer()->selectVal($I,$_,$n,$X);}function
is_blob(array$n){return
preg_match('~blob|bytea|raw|file'.(JUSH=="mssql"?'|binary|image':'').'~',$n["type"])&&!in_array($n["type"],idx(driver()->structuredTypes(),'User types',[]));}function
is_identity_always(array$n){return$n["auto_increment"]&&(JUSH=="mssql"||$n["default"]=="GENERATED ALWAYS AS IDENTITY");}function
is_mail($rd){$Ha='[-a-z0-9!#$%&\'*+/=?^_`{|}~]';$bd='[a-z0-9]([-a-z0-9]{0,61}[a-z0-9])';$Jj="$Ha+(\\.$Ha+)*@($bd?\\.)+$bd";return
is_string($rd)&&preg_match("(^$Jj(,\\s*$Jj)*\$)i",$rd);}function
is_url($Q){$bd='[a-z0-9]([-a-z0-9]{0,61}[a-z0-9])';return
preg_match("~^((https?):)?//($bd?\\.)+$bd(:\\d+)?(/\\S*)?(\\?\\S*)?(#\\S*)?\$~iD",$Q);}function
is_ipv6($na){$Oe='[\da-f]{1,4}';$dg='\d{1,3}(\.\d{1,3}){3}';return
preg_match("~^(($Oe:){7}$Oe|($Oe:){6}$dg|(($Oe:)*$Oe)?::(($Oe:)*($Oe|$dg))?)$~iD",$na);}function
is_shortable(array$n){return!preg_match('~'.number_type().'|date|time|year~',$n["type"]);}function
url_host($rf){return(strpos($rf,":")!==false?"[$rf]":$rf);}function
server_parts(array$Dj){return["scheme"=>(string)$Dj["scheme"],"host"=>(string)$Dj["host"],"port"=>(string)$Dj["port"],"socket"=>(string)$Dj["socket"],"path"=>(string)$Dj["path"],];}function
parse_server($N){if($N=="")return
server_parts([]);if($N[0]==":"&&!is_ipv6($N)){$Qk=substr($N,1);if(preg_match('~^\d+$~D',$Qk))return
server_parts(["port"=>$Qk]);return(preg_match('~^/[-\w.:/]*$~D',$Qk)?server_parts(["socket"=>$Qk]):null);}$nl="";if(preg_match('~^([-+.\w]+)://~',$N,$A)){$nl=strtolower($A[1]);$N=substr($N,strlen($A[0]));}if(preg_match('~^\[(.+)](:(\d+))?(/[-\w./]*)?$~D',$N,$A))return(is_ipv6($A[1])?server_parts(["scheme"=>$nl,"host"=>$A[1],"port"=>$A[3],"path"=>$A[4]]):null);if(is_ipv6($N))return
server_parts(["scheme"=>$nl,"host"=>$N]);if(preg_match('~^(/[-\w./]*)(:(\d+))?$~D',$N,$A))return
server_parts(["scheme"=>$nl,"host"=>$A[1],"port"=>$A[3]]);return(preg_match('~^([-\w.]*)(:(\d+))?(/[-\w./]*)?$~D',$N,$A)?server_parts(["scheme"=>$nl,"host"=>$A[1],"port"=>$A[3],"path"=>$A[4]]):null);}function
count_rows($R,array$Z,$fg,array$Oe){$G=" FROM ".table($R).($Z?" WHERE ".implode(" AND ",$Z):"");return($fg&&(JUSH=="sql"||count($Oe)==1)?"SELECT COUNT(DISTINCT ".implode(", ",$Oe).")$G":"SELECT COUNT(*)".($fg?" FROM (SELECT 1$G GROUP BY ".implode(", ",$Oe).") x":$G));}function
slow_query($G){$Zl=driver()->slowQuery($G,adminer()->queryTimeout());ob_flush();flush();return@get_key_vals(($Zl?:$G),null,false);}function
get_token(){$zk=rand_string();return
bin2hex($zk^"$_SESSION[token]").":$zk";}function
verify_token(){list($vn,$zk)=explode(":",$_POST["token"]);$sl=$_SESSION["token"];return
is_string($sl)&&strlen($zk)==strlen($sl)&&bin2hex($zk^$sl)===$vn&&in_array($_SERVER["HTTP_SEC_FETCH_SITE"],["","same-origin"]);}function
compress_alphabet(){return
strtr(implode(range('"','~')),"'\\","!\n");}function
decompress_string($Q,$Pc=""){$ya=array_flip(str_split(compress_alphabet()));$y=strlen($Q);$vo=($y?13*($y-1)/2-$ya[$Q[0]]:0);$Xa="";$Qk=0;$Rk=0;for($s=1;$s<$y;$s+=2){$Qk=($Qk<<13)+$ya[$Q[$s]]*93+$ya[$Q[$s+1]];$Rk+=13;while($Rk>=8&&$vo>=8){$Rk-=8;$vo-=8;$Xa
.=chr($Qk>>$Rk);$Qk&=(1<<$Rk)-1;}}if($Xa=="")return"";if($Pc!=""&&function_exists('inflate_init'))return
inflate_add(inflate_init(ZLIB_ENCODING_RAW,['dictionary'=>$Pc]),$Xa,ZLIB_FINISH);return($Pc==""&&function_exists('gzinflate')?gzinflate($Xa):inflate($Xa,$Pc));}function
inflate($Xa,$Pc=""){$Kg=[3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258];$Lg=[0,0,0,0,0,0,0,0,1,1,1,1,2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,0];$Tc=[1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145,8193,12289,16385,24577];$Vc=[0,0,0,0,1,1,2,2,3,3,4,4,5,5,6,6,7,7,8,8,9,9,10,10,11,11,12,12,13,13];$I=$Pc;$F=0;do{$le=inflate_bits($Xa,$F,1);$U=inflate_bits($Xa,$F,2);if(!$U){$F=($F+7)&~7;$y=inflate_bits($Xa,$F,16);$F+=16;$I
.=substr($Xa,$F>>3,$y);$F+=$y<<3;}else{if($U==1){$Tg=array_merge(array_fill(0,144,8),array_fill(0,112,9),array_fill(0,24,7),array_fill(0,8,8));$Wc=array_fill(0,30,5);}else{$Sg=inflate_bits($Xa,$F,5)+257;$Uc=inflate_bits($Xa,$F,5)+1;$C=[16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15];$_h=array_fill(0,19,0);$zh=inflate_bits($Xa,$F,4)+4;for($s=0;$s<$zh;$s++)$_h[$C[$s]]=inflate_bits($Xa,$F,3);$Ah=inflate_table($_h);$Mg=[];while(count($Mg)<$Sg+$Uc){$Hm=inflate_symbol($Xa,$F,$Ah);if($Hm==16)$Mg=array_merge($Mg,array_fill(0,inflate_bits($Xa,$F,2)+3,end($Mg)));elseif($Hm==17)$Mg=array_merge($Mg,array_fill(0,inflate_bits($Xa,$F,3)+3,0));elseif($Hm==18)$Mg=array_merge($Mg,array_fill(0,inflate_bits($Xa,$F,7)+11,0));else$Mg[]=$Hm;}$Tg=array_slice($Mg,0,$Sg);$Wc=array_slice($Mg,$Sg);}$Ug=inflate_table($Tg);$Yc=inflate_table($Wc);while(($Hm=inflate_symbol($Xa,$F,$Ug))!=256){if($Hm<256)$I
.=chr($Hm);else{$y=$Kg[$Hm-257]+inflate_bits($Xa,$F,$Lg[$Hm-257]);$Xc=inflate_symbol($Xa,$F,$Yc);$xi=strlen($I)-$Tc[$Xc]-inflate_bits($Xa,$F,$Vc[$Xc]);for($s=0;$s<$y;$s++)$I
.=$I[$xi+$s];}}}}while(!$le);return($Pc==""?$I:substr($I,strlen($Pc)));}function
inflate_bits($Xa,&$F,$jc){$I=0;for($s=0;$s<$jc;$s++){$I+=((ord($Xa[$F>>3])>>($F&7))&1)<<$s;$F++;}return$I;}function
inflate_table(array$Mg){$R=[];$Eb=0;for($Ya=1;$Ya<=max($Mg);$Ya++){foreach($Mg
as$Hm=>$y){if($y==$Ya){$R[$Ya][$Eb]=$Hm;$Eb++;}}$Eb<<=1;}return$R;}function
inflate_symbol($Xa,&$F,array$R){$Eb=0;$Ya=0;do{$Eb=($Eb<<1)+inflate_bits($Xa,$F,1);$Ya++;}while(!isset($R[$Ya][$Eb]));return$R[$Ya][$Eb];}function
script($em,$zn="\n"){return"<script".nonce().">$em</script>$zn";}function
script_src($ho,$Ec=false){return"<script src='".h($ho)."'".nonce().($Ec?" defer":"")."></script>\n";}function
nonce(){return' nonce="'.get_nonce().'"';}function
on($Hd,$Xe,$Ba=null){$Da=[];foreach(array_slice(func_get_args(),2)as$X)$Da[]=json_encode($X,JSON_UNESCAPED_UNICODE);return" data-on$Hd='".str_replace(['&','<',"'"],['&amp;','&lt;','&#039;'],"$Xe(".implode(", ",$Da).")")."'";}function
input_hidden($B,$Y=""){return"<input type='hidden' name='".h($B)."' value='".h($Y)."'>\n";}function
input_token(){return
input_hidden("token",get_token());}function
target_blank(){return' target="_blank" rel="noreferrer noopener"';}function
h($Q){return
str_replace(['&','<','"',"'","\0"],['&amp;','&lt;','&quot;','&#039;','&#0;'],$Q);}function
nl_br($Q){return
str_replace("\n","<br>",$Q);}function
checkbox($B,$Y,$vb,$wg="",$c="",$Ab="",$Ag=""){$I="<input type='checkbox' name='".h($B)."' value='".h($Y)."'".($vb?" checked":"").($wg==""&&$Ab?" class='$Ab'":"").($Ag?" aria-labelledby='$Ag'":"").$c.">";return($wg!=""?"<label".($Ab?" class='$Ab'":"").">$I".h($wg)."</label>":$I);}function
optionlist($Ri,$zl=null,$lo=false){$I="";foreach($Ri
as$pg=>$W){$Ti=[$pg=>$W];if(is_array($W)){$I
.='<optgroup label="'.h($pg).'">';$Ti=$W;}foreach($Ti
as$x=>$X)$I
.='<option'.($lo||is_string($x)?' value="'.h($x).'"':'').($zl!==null&&($lo||is_string($x)?(string)$x:$X)===$zl?' selected':'').'>'.h($X);if(is_array($W))$I
.='</optgroup>';}return$I;}function
group_system(array$Uh,$ml=false){$I=[];$Im=[];foreach($Uh
as$B){if($ml?driver()->isSystem(DB,$B):driver()->isSystem($B))$Im[]=$B;else$I[]=$B;}if($Im)$I[sprintf('System%s','')]=$Im;return$I;}function
html_select($B,array$Ri,$Y="",$c="",$Ag=""){static$wg=0;$zg="";if(!$Ag&&substr($Ri[""],0,1)=="("){$wg++;$Ag="label-$wg";$zg="<option value='' id='$Ag'>".h($Ri[""]);unset($Ri[""]);}return"<select name='".h($B)."'".($Ag?" aria-labelledby='$Ag'":"")."$c>".$zg.optionlist($Ri,$Y)."</select>";}function
html_radios($B,array$Ri,$Y="",$Cl=""){$I="";foreach($Ri
as$x=>$X)$I
.="<label><input type='radio' name='".h($B)."' value='".h($x)."'".($x==$Y?" checked":"").">".h($X)."</label>$Cl";return$I;}function
confirm($th=""){return
on('click','confirmClick',$th?:'Are you sure?');}function
print_fieldset($t,$Jg,$Co=false){echo"<fieldset><legend id='legend-$t'>","<a href='#fieldset-$t' class='toggle'>$Jg</a>","</legend>","<div id='fieldset-$t'".($Co?"":" class='hidden'").">\n";}function
bold($Za,$Ab=""){return($Za?" class='active $Ab'":($Ab?" class='$Ab'":""));}function
js_escape($Q){return
str_replace("<","\\x3C",addcslashes($Q,"\r\n'\\"));}function
js_escape_re($Q){return
addcslashes(preg_quote($Q,"/"),"\r\n");}function
pagination_href($D){return
remove_from_uri("page|next").($D?"&page=$D".($_GET["next"]!=""?"&next=".url_escape($_GET["next"]):""):"");}function
pagination($D,$qc){return" ".($D==$qc?($D?"<b>".($D+1)."</b>":$D+1):'<a href="'.h(pagination_href($D)).'">'.($D+1)."</a>");}function
hidden_fields(array$lk,array$Af=[],$ak=''){$I=false;foreach($lk
as$x=>$X){if(!in_array($x,$Af)){if(is_array($X))hidden_fields($X,[],$x);else{$I=true;echo
input_hidden(($ak?$ak."[$x]":$x),$X);}}}return$I;}function
hidden_fields_get(){echo(sid()?input_hidden(session_name(),session_id()):''),($_GET["ext"]?input_hidden("ext",$_GET["ext"]):""),(isset($_GET[DRIVER])?input_hidden(DRIVER,SERVER):""),input_hidden("username",$_GET["username"]);}function
on_upload_progress(&$fo){$fo=(ini_bool("session.upload_progress.enabled")&&ini_get("session.upload_progress.name")?rand_string():"");return($fo?on('submit','uploadProgress',ME."upload=$fo",SESSION_NAME."=$fo"):"");}function
file_input($c,$Qk=""){$fh="max_file_uploads";$gh=ini_get($fh);$lh="upload_max_filesize";$mh=ini_bytes($lh);$Wj=ini_bytes("post_max_size");if($Wj&&$Wj<$mh){$lh="post_max_size";$mh=$Wj;}$nh=ini_get($lh);return(ini_bool("file_uploads")?"<input type='file'$c".on('change','fileChange',(int)$gh,sprintf('Increase %s.',"$fh = $gh"),$mh,sprintf('Increase %s.',"$lh = $nh")).">$Qk":'File uploads are disabled.');}function
enum_input($U,$c,array$n,$Y,$ud=""){preg_match_all("~".driver()->enumLength."~",$n["length"],$bh);$ak=($n["type"]=="enum"?"val-":"");$vb=(is_array($Y)?in_array("null",$Y):$Y===null);$I=($n["null"]&&$ak?"<label><input type='$U'$c value='null'".($vb?" checked":"")."><i>$ud</i></label>":"");foreach($bh[0]as$X){$X=stripcslashes(idf_unescape($X));$vb=(is_array($Y)?in_array($ak.$X,$Y):$Y===$X);$I
.=" <label><input type='$U'$c value='".h($ak.$X)."'".($vb?' checked':'').'>'.h(adminer()->editVal($X,$n)).'</label>';}return$I;}function
input(array$n,$Y,$r,$Oa=false,$co=false,$Ag=""){$B=h(bracket_escape($n["field"]));echo"<td class='function'>";$Ad=driver()->enumLength($n);if($Ad){$n["type"]="enum";$n["length"]=$Ad;}$Ri=($n["type"]=="enum"||$n["type"]=="set");if(is_array($Y)&&!$r&&!$Ri)$r="json";$mg=($r=="json"||preg_match('~^jsonb?$~',$n["full_type"]));if($mg&&$Y!=''&&(JUSH!="pgsql"||$n["type"]!="json")&&(is_array($Y)||!$_POST["save"])){$qe=JSON_PRETTY_PRINT|JSON_UNESCAPED_SLASHES|JSON_UNESCAPED_UNICODE;$Y=(is_array($Y)?json_encode($Y,$qe):json_encode_exact(json_decode_exact($Y),$qe));}$Pk=($co&&is_identity_always($n));if($Pk&&!$_POST["save"])$r=null;$Ie=(isset($_GET["select"])||$Pk?["orig"=>'original']:[])+adminer()->editFunctions($n);$c=" name='fields[$B]".($Ri?"[]":"")."'".($Oa?" autofocus":"");$_g=($Ag?" aria-labelledby='$Ag'":"");if(!$Ri)$c
.=$_g;echo
driver()->unconvertFunction($n)." ";$R=$_GET["edit"]?:$_GET["select"];if($n["type"]=="enum")echo
h($Ie[""])."<td>".adminer()->editInput($R,$n,$c,$Y);else{$Ze=(in_array($r,$Ie)||isset($Ie[$r]));$me=0;foreach($Ie
as$x=>$X){if($x===""||!$X)break;$me++;}echo(count($Ie)>1?"<select name='function[$B]'$_g".on('change','functionChange').on_help_value('^SQL$').">".optionlist($Ie,$r===null||$Ze?$r:"")."</select>":h(reset($Ie)))."<td".($me&&count($Ie)>1?on('input','skipOriginal',$me):"").">";$Tf=adminer()->editInput($R,$n,$c,$Y);if($Tf!="")echo$Tf;elseif(preg_match('~bool~',$n["type"]))echo"<input type='hidden'$c value='0'>"."<input type='checkbox'".(preg_match('~^(1|t|true|y|yes|on)$~i',$Y)?" checked":"")."$c value='1'>";elseif($n["type"]=="set")echo
enum_input("checkbox",$c,$n,(is_string($Y)?explode(",",$Y):$Y));elseif(is_blob($n)&&ini_bool("file_uploads"))echo"<input type='file' name='fields-$B'$_g>";elseif($mg)echo"<textarea$c cols='50' rows='12' class='jush-json'>\n".h($Y).'</textarea>';elseif(($in=preg_match('~text|lob|memo~i',$n["type"]))||preg_match("~\n~",$Y)){if($in&&JUSH!="sqlite")$c
.=" cols='50' rows='12'";else{$K=min(12,substr_count($Y,"\n")+1);$c
.=" cols='30' rows='$K'";}echo"<textarea$c>\n".h($Y).'</textarea>';}else{$Qn=driver()->types();$On=$Qn[$n["type"]];$Ea=preg_match('~\[]~',$n["full_type"]);if($Ea)$oh=0;elseif(preg_match('~date|time|year~',$n["type"])){$Zj=($n["length"]==""&&JUSH=="pgsql"?6:$n["length"]);$Ae=(preg_match('~time~',$n["type"])&&preg_match('~^[1-9]\d*$~',$Zj)?$Zj+1:0);$oh=($On?$On+$Ae:0);}elseif(!preg_match('~int|vector~',$n["type"])&&preg_match('~^(\d+)(,(\d+))?$~',$n["length"],$A))$oh=(preg_match("~binary~",$n["type"])?2:1)*$A[1]+($A[3]?1:0)+($A[2]&&!$n["unsigned"]?1:0);else$oh=($On?$On+($n["unsigned"]?0:1):0);echo"<input".((!$Ze||$r==="")&&preg_match('~^'.int_type().'$~',$n["type"])&&!$Ea?" type='number'":"")." value='".h($Y)."'".($oh?" data-maxlength='$oh'":"").(preg_match('~char|binary~',$n["type"])&&$oh>20?" size='".($oh>99?60:40)."'":"")."$c>";}echo
adminer()->editHint($R,$n,$Y),(count($Ie)>1?script("fire(qs('select', qsl('td').previousSibling), 'change');",""):"");}}function
process_input(array$n){$u=bracket_escape($n["field"]);$r=idx($_POST["function"],$u);if($r=="orig")return(preg_match('~^CURRENT_TIMESTAMP~i',$n["on_update"])?idf_escape($n["field"]):false);if($r=="NULL")return"NULL";if(is_blob($n)&&ini_bool("file_uploads")){$ge=get_file("fields-$u");if(!is_string($ge))return
false;return(JUSH=="sql"?"_binary".q($ge):driver()->quoteBinary($ge));}$Y=idx($_POST["fields"],$u);if($Y===null){if(!isset($_FILES["fields"]["name"][$u]))return
false;$Y="";}if($n["type"]=="enum"||driver()->enumLength($n)){$Y=idx($Y,0);if($Y=="orig"||!$Y)return
false;if($Y=="null")return"NULL";$Y=substr($Y,4);}if($n["auto_increment"]&&$Y=="")return
null;if($n["type"]=="set")$Y=implode(",",(array)$Y);if($r=="json"){$Y=json_decode($Y);if(!is_array($Y)&&!is_object($Y))return
false;return$Y;}return
adminer()->processInput($n,$Y,$r);}function
jump_input(){$Bg=['select'=>'select','insert'=>'insert','search'=>(support("table")?'Search data in tables':''),'schema'=>'Schema','database'=>'Database',];$I="<span id='jump'><input type='search' form='jump-form' name='filter' value='".h($_GET["filter"])."'"." placeholder='".'Search'."' aria-label='".'Search'."' autocomplete='off' autocapitalize='off'"." role='combobox' aria-expanded='false' aria-autocomplete='list' aria-controls='jump-list'".on('input','jumpInput').on('keydown','jumpKeydown');foreach($Bg
as$x=>$X)$I
.=($X!=""?" data-$x='".h($X)."'":"");return"$I><input type='submit' form='jump-form' value='".'Search'."' class='hidden'></span> ";}function
search_tables($G,$Ji=""){$_GET["where"]=[["op"=>$Ji,"val"=>$G]];$Bl="<ul>\n";foreach(table_status('',true)as$R=>$S){$B=adminer()->tableName($S);if(isset($S["Engine"])&&$B!=""&&(!$_POST["tables"]||in_array($R,$_POST["tables"]))){$H=connection()->query("SELECT".limit("1 FROM ".table($R)," WHERE ".implode(" AND ",adminer()->selectSearchProcess(fields($R),[],$S)),1));if(!$H||$H->fetch_row()){$hk="<a href='".h(ME."select=".url_escape($R)."&where[0][op]=".url_escape($_GET["where"][0]["op"])."&where[0][val]=".url_escape($_GET["where"][0]["val"]))."'>$B</a>";echo"$Bl<li>".($H?$hk:"<p class='error'>$hk: ".adminer()->error())."\n";$Bl="";}}}echo($Bl?"<p class='message'>".'No tables.':"</ul>")."\n";}function
on_help($in,$Wl=0){return
on('mouseover','helpMouseover',$in,$Wl).on('mouseout','helpMouseout');}function
on_help_value($Ik="",$Ok=""){return
on('mouseover','helpValueMouseover',$Ik,$Ok).on('mouseout','helpMouseout');}function
edit_form($R,array$o,$J,$co,$m='',$G='',$mn=''){$Qm=adminer()->tableName(table_status1($R,true));page_header(($co?'Edit':'Insert'),$m,["select"=>[$R,$Qm]],$Qm);adminer()->editRowPrint($R,$o,$J,$co,$G,$mn);if($J===false){echo"<p class='error'>".'No rows.'."\n";return;}echo"<form method='post' enctype='multipart/form-data' id='form'>\n";$pd=false;$Jo=($co&&!isset($_GET["select"])?where_columns($o):[]);$ec=(count($Jo)!=count($o));if(!$ec)$Jo=[];if(!$o)echo"<p class='error'>".'You have no privileges to update this table.'."\n";else{echo"<table class='layout nowrap'".on('keydown','editingKeydown').">\n";$Oa=!$_POST;$s=0;foreach($o
as$B=>$n){$wg="label-field-".($s++);echo"<tr".($Jo[$B]?on('change','whereChange'):"")."><th id='$wg'>".adminer()->fieldName($n);$l=idx($_GET["set"],bracket_escape($B));if($l===null){$l=$n["default"];if($n["type"]=="bit"&&preg_match("~^b'([01]*)'\$~",$l,$Kk))$l=$Kk[1];if(JUSH=="sql"&&preg_match('~binary~',$n["type"]))$l=bin2hex($l);}$Y=($J!==null?($n["type"]=="set"&&is_array($J[$B])?implode(",",$J[$B]):(is_bool($J[$B])?+$J[$B]:$J[$B])):(!$co&&$n["auto_increment"]?"":(isset($_GET["select"])?false:$l)));if(!$_POST["save"]&&is_string($Y))$Y=adminer()->editVal($Y,$n);if(($co&&!isset($n["privileges"]["update"]))||$n["generated"])echo"<td class='function'><td>".($J===null&&$n["generated"]&&is_string($Y)?"<code class='sql jush-".JUSH."'>".h($Y)."</code>":select_value($Y,'',$n,null));else{$pd=true;$r=($_POST["save"]?idx($_POST["function"],bracket_escape($B),""):($co&&preg_match('~^CURRENT_TIMESTAMP~i',$n["on_update"])?"now":($Y===false?null:($Y!==null?'':'NULL'))));if(!$_POST&&!$co&&$Y==$n["default"]&&($n["default_sql"]||preg_match('~^[\w.]+\(~',$Y)))$r="SQL";if(preg_match("~time~",$n["type"])&&preg_match('~^CURRENT_TIMESTAMP~i',$Y)){$Y="";$r=(in_array("now",adminer()->editFunctions($n))?"now":"current_timestamp");}if(preg_match("~date~",$n["type"])&&preg_match('~^CURRENT_DATE~i',$Y)){$Y="";$r=(in_array("now",adminer()->editFunctions($n))?"now":"current_date");}if($n["type"]=="uuid"&&$Y=="uuid()"){$Y="";$r="uuid";}if($Oa!==false)$Oa=($n["auto_increment"]||$r=="now"||$r=="uuid"?null:true);input($n,$Y,$r,$Oa,$co,$wg);if($Oa)$Oa=false;}}if(driver()->primary!=""&&!fields($R))echo"<tr>"."<th><input name='field_keys[]'".on('input','fieldChange').">"."<td class='function'>".html_select("field_funs[]",adminer()->editFunctions(["null"=>isset($_GET["select"])]))."<td><input name='field_vals[]'>";echo"</table>\n";}echo"<p>\n";if($pd){echo"<input type='submit' value='".'Save'."'>\n";if(!isset($_GET["select"])&&$ec){$Qc=($Jo&&($m!=""||adminer()->error!="")?" disabled":"");echo"<input type='submit' name='insert' value='".($co?'Save and continue editing':'Save and insert next')."' title='Ctrl+Shift+Enter'$Qc".($co?on('click','ajaxForm','Saving…'):"").">\n";}}echo($co?"<input type='submit' name='delete' value='".'Delete'."'".confirm().">\n":"");if(isset($_GET["select"]))hidden_fields(["check"=>(array)$_POST["check"],"clone"=>$_POST["clone"],"all"=>$_POST["all"]]);echo
input_hidden("referer",(isset($_POST["referer"])?$_POST["referer"]:$_SERVER["HTTP_REFERER"])),input_hidden("save",1),input_token(),"</form>\n";}function
repeat_pattern($Jj,$y){return
str_repeat("$Jj{0,65535}",$y/65535)."$Jj{0,".($y%65535)."}";}function
shorten_utf8($Q,$y=80,$Cm="",array$Kj=[]){if(!preg_match("(^(".repeat_pattern("[\t\r\n -\x{10FFFF}]",$y).")($)?)u",$Q,$A))preg_match("(^(".repeat_pattern("[\t\r\n -~]",$y).")($)?)",$Q,$A);$y=strlen(isset($A[2])?$A[1]:preg_replace('~\n[^\n]*\z~',"\n",$A[1]));return
highlight_matches($Q,$Kj,$y).$Cm.(isset($A[2])?"":"<i>…</i>");}function
highlight_matches($Q,array$Kj,$y=null){if($y===null)$y=strlen($Q);$I="";$F=0;if($Kj&&@preg_match_all("((?|".implode("|",$Kj)."))su",$Q,$bh,PREG_OFFSET_CAPTURE)){foreach($bh[0]as$A){list($in,$tm)=$A;if($in!=""&&$tm<$y){$wd=min($tm+strlen($in),$y);$I
.=h(substr($Q,$F,$tm-$F))."<mark>".h(substr($Q,$tm,$wd-$tm))."</mark>";$F=$wd;}}}return$I.h(substr($Q,$F,$y-$F));}function
icon($uf,$B,$tf,$pn,$c=""){return"<button ".($B?"type='submit' name='$B'":"draggable='true' tabindex='-1'")." title='".h($pn)."' class='icon icon-$uf".($B?"":" jsonly")."'$c><span>$tf</span></button>";}function
copy_icon(){$ic='Copy';return"<a href='' class='jsonly icon-copy' title='$ic'><span>$ic</span></a>";}if(isset($_GET["file"])){if($_SERVER["HTTP_IF_MODIFIED_SINCE"]){header("HTTP/1.1 304 Not Modified");exit;}header("Expires: ".gmdate("D, d M Y H:i:s",time()+365*24*60*60)." GMT");header("Last-Modified: ".gmdate("D, d M Y H:i:s")." GMT");header("Cache-Control: immutable");ini_set("zlib.output_compression",'1');if($_GET["file"]=="default.css"){header("Content-Type: text/css; charset=utf-8");echo
decompress_string(')c(GViDWPFloQuDeeQUO^DgIF+y?4O<cX<jDcJA*[iuQ/YeF96jOuG0x[iu&n>{/Lt(peel""twnUSV4BjfRQHIaBSj#}4}^YKK<$BQMFP!+g0;Oaei]~TuoHWgJWsnlo=Q<zp
uKaG7hs1<!+Oi==O^}->/9Ea]~3synPV<Bm<c_L,Wm<:hI3>D]aslZ$SmG>H4Jg&]_G3uM_JP:Uxi;FAxIn_^J<D92mCE[jOq`wQHqqX[abvndl6
BuYT?K{gCgwCMO.[Bh>G.8O8j4cIh5,JaCXgWkoIQ!Xe%"4xCJ:#SsY.cQ)wF)[oAV@<X0jd2+]KMoD[>B4-v8{,,5LHUM34%n.ryR|:FR{0:aICtMI@=)$E^(E*:+o^~E%/JJVY<6`t<36)7mKyhI2:4Q%)Fo6^*oXn"r:NoSCF7=8WtpI91EqD&q]%mr`%zJG0Us@Lmi0lzD?Jm_.!%96.
05-6$9gJ5ax@d2@W#%4dOJ)dKrIhH<fII!d{G[[I[ajMju&sY5,h-_prPbj1%#EWXF1Gq.K+lD:sy4U_,<r&5^8e0eNI+ZclG?lfYe9UG!7:$;LSenK}0zA}Hr"r6Hk&7{RDK%2"Lqg8d<iC84Z1HzadoTQIv^Nm637v.T[>ekSylqlA2,Sd0UOW[GOnj]?I(rr3D?<fp#f77<J++3-&%V.~ZnmNJH[y]`-^0uG@G4iId}ogQQE
<?w%giV}f@vlXb
MvCbX8f:=d3Ax]qKEp-m^PAQ60knO9)+,(K`(k_*pRZtYK2oEe>T<T19
8/KE0QRqMQ2Zi{y|s_*Z*3nf*SKkX~pV^ZNE&eF+E=*;AA"3>99[b}$CN/W3C*?dXP.!6E:7&
8DN`6p1]rtfE4<_
f(P[Ux2ry0nf<PY]XTU^Ll=8vSj8kmWn;8oo8dfJYdbKvrr6d%L0F6vmh%?=RDtJ>od.Kf_;-K&lem4.[s6-U8?_qZ!30>e
#,<5F60=.DmmVj*!6Y,vLqPc2443S*-I32v==XWfqK[TF2if,l72YBe~P:GUq|
X/rlx#"KguG#c7PC`orer$85!$5Tj8oa_"6XJgGlS7}9bUBF
:+9e"$IUt8G/YUY$<R%(D.F*RHQ:R>7?7T
:;`qB5t:65dN2oNk|;n3M^iUQN&@e-?9zZ?.b`%JIj8_J)
`cMhjz
][wofYiC
gdGrH?eQrkjyw-N|Be##pH#<Lc>6W5y#!tpHi439wyIApL)uX2<QNy,BPQ4}75%o0I.;0i;.J%(pu9KQ^{&h)*yu9S-q@n7`rr$s$qf78+R|D,B"/R"Sd})z=(Ed>Q,IpF&r#&g"P}1G<Cq&*"[f?fU85I0e::"@.fa;1W7q(QoXN">i)rx,jnB>]4-}`5EFEN4C2Z&IW"dxGF(]u[$EwudHf#X>!zsbDN31mN7/?E[{/U:1;Zw/e{YysExxYZM6eH,KIC1x72,.aQ"rHSs99nJ%d
Nf7^n6N:mxZXNKlGB4T*hRa*>nL-ZO^pl/$W=|^uQr`Pd"B;
5Ztg*$}E[pbUg5NY@=se`iV;,T0NVF7p,3`HFXRCH"j%tYQJFf~)h-uKw4BIUbI,&<}AFHP4ApY.r;;
0m?fQ4<mpL)wya|rpAEHX6"EK.xg.u:X]QZ:I>Q:_e*oVAtEIG8Tw]6#ura,4q,yjoUK{2x2Q<s8V!8YX_QZgJJVf!wdV]qWh?6^^48=msu1g(B%jO@Dv/krFZ<gQ(h$6BBa%/]=1Os^zfTZMn684",4rZmBm6f-)1Q!p%D6-azWWSqrT0PgSB90R<.2nK~x
@oln1hq7O+Aq%HS^!j31w6P.*!P1Fuez2Hg2F7[wTUAMI[!7daU^NVgGj,(*sud9I%PQ:?as)ZeRjm"7P!3F7)7cfrnHqB]TUQn&*~?yBd/f*H:J]~6,#9nu3646kl/VY2-F"pVVvb/4Lp@yY>^%1i#[
R#?q]:E,DDTcKxEsah{FO5ql6##D.^U
9lP7cB+#dtG9=_ce&gubW4L;gi_v{,[Bu/ze2=6C3f0v;.gnQ+=Cqy>Wu7aS3m`=/9eotIE"WigNR6W[xiMjqP#7g)xry3KMzUQILw~5o"/"fVz]8&i4~"H@}!v^cIlk>nf(j00GV!c%w0u3N[XQ
4FCk-&%,qxg03ekJnCA/fJ*AGxq_6O8@)];9={1=b&UTTX$uBrk%#QoM:r&huE`/FzQL%NbKRzbMiAQN1Ty)!IWWFXDRh#D$91F4
aj>R#u`<W4t1Gle.GCy3hYOE$`:H]m4pBN@#9c?>~nU
@7-Ts2bRIB}*[NjBCVhMH5h.+HLiA,7hUq{H!:=di6gt-W.qJ_sHC5xy5P%LOiv>bQJ<Z?HnK;:0#8c.~brLL`#,5i"u]n~o<#llm)#vxUI2%yZZJhA<;wp.UB3bs3?6)>2ZI%qQndQ
T]5gzW2-n?gm@"p)H<w^@Fw?@2[KO<H@NPr9x6J2WkpFe#_:`sS;
GXbLGn+r)`Eo4ey<#;J%XTCwn0,>=p[>U_a"J;kW/pDY/_x_#)w-v7s`C$?Nlw!-H=ZqKs
`:vt@c?@J.4:qc5ZZgXGjTRuV45fbr?[%$Hvf$MkWC>ULwvjWX1Z9?~XGV,[XDs?o?GgmHN0_X
L^]0=@$D;[IS8u/J_#n,0"_GG[WS3rWgE=3dmk`L<$?
THTnl7Rf#X9pU5%{6FM8t
I"gBZqYQyz!f`0z#-o%5vUX*dsG.A]a_0M%"K9)Qw#e
mHtqBU79kPRdi|e-EZp{H|_&7)/
N_I.m5%,Z0o/OGXvnRm#[x6ekMvnjMM3UUP!TBn1O![*hz>"Kr1]&D
W
Z5$v%dUWG=7$;-<ECt^3+%DW=XK:
1"K0qn_2.@)LiPG_n[^PVQqCWQ`==P0+jkvK@1KknKh.ZwoeA6
~eznxnCbm?Mwo.#,*,qM37xV/pIbYBwnSQXS>oWa5xkV+W
xb92pkfK,yb9[PvzK|@1rjy2R(.Y;"x"^5:&T*TqJDr%=@qh_:UzXhcD!0WGGXZ;yEhiFKUTJ*Kk8#wWEi"Mc@aVQY;h8#n~=O$i2A6b^-g0Z?)E$qWnlMSRpkmM(mVM`cp&LSsrxAssM"o(_.&{uj1Xcp2GCsT},D0p+JVt$a2<WI
fmg7|`7/[LodN6i,FG
Q_??cJuY,CbYEVVtJx:2vlAyr)N!P)bs2PMq/jUtW.SQ5z$axfc5c)RwY&R"IqTc+FbU55Jy>*y>j
qeskK>9ywq93J2i_3{+-9H6gB(dNv:C0"!b`d2,:^XdZ[jbQ(O%~EIXlv<xqlWr2DgXucm1h/pDKu_2]8c(m!>O;3g7EaWUfEM;VJGF~86X%DB>~Kmc16H]prlDLk?X##s*OJpy/^M2(Ft=+=]M~rEWLI/(Ed`d-,gNPb3UZ#r[_MiN@I0qisyAblwd1>p(*@od#I^OxQMysaxAt^Pw2;txV)Vh}oeAll&+33dRQBmh/vH(B@rt.Lo!(^Tct`z?^C~9Q&xn2/KRZ"rh+?]s,QS>XrDPIDS)Pp?5U!K1]qjZ_7tadl)(w-8F~->nbf>=;
T*5>HOv^S*De*8<5mnd9QO})f+}L(vmCc7r2=r[wa[~;NWpr<ZYgB"O[n_H!b<Fx_N6Y^nT
1D++zt@cqt%Fpi8ok7zmFDkhpZGATQv]O##sDJ>P|&)lX6(1p5iU]AbU25gPwQ9hCX$xu7sVPdrG5@|CG*]*d7fsUy|tXV3Z<o_QFu#l=vfIBEIl,MWlNkGc%kS1NI$!>tP`r)/jwQJ0Mmz+t$uy#lFKoS>fV88!HKxp+=qR<(6ZyH>m|pRmAw,a&Z"aE6pVz/fW0DEr0qr$$sEB1i_k15[L9S>/iAS]NV-74b>Xd+.gv>>0qF6Yx6[g2_A9b;fX5Hm,Jojgkw0"rWp9iC`l<1h+z
QY"cvdCodF)?W,7v|ce>a,9:1y&E*f*$SqJE&Pm?nZQ%D#xo8SXyNj#ke]eN}tE3|AyB9K-+DA><h1(jZps!qH-wO+@ABI?jd/*<J_B,@<HcsUx56fADck+,(Ft.`h
0J1^GL;Yws*)pU`J
Y^N&##tKUjZ9}WYO~q-a*4=misg7^qV_sdlZ{,I_Kj]urbQktoM^6`BH@LttF!>Rtl)FqHveX!0T^[#A7nsg58]a:;>Iiiu+{[OQG5z9Wy_-{!3jE4(.Jl"yh/N>6bi1`xO0dK00KndG4-+IOC9-i
MtAK{J_F]^-[_K5f}*#W8s">W:?;y3u8+SZ65SeUq:K8>5EuOf6,LB,AZ/TF.7wF%E8refF-oEV/x]Uu%,[9MaYdbpKG_;BeQUW?Gd4Z:Qljb*A00N`(zi:9#0M/0sj2rAKk0W*/I$q7+RSe{:"yrN0S8:{YiJ!5KuSIqBcB(_f$YnJAoqCJHy@s#%m(6UjP3oO;K$?WZN;.eN@"suLeyu7Om:3I>rG/!Bvka;56`hT*ktV*xWXZ<H$eqt$j`ovPRn,.pNza>1#/Du5#nhVUr2h8dG-TUlGF(7[Y/TuNOA,^g4edCldg.MkqwVfB%]WD~e#+h#rwG"md(2yx<,+rk*TmtNIjfE8Lu)oyywJ.BR(b#Xdc?gTHmG":|eN@RD+AX]HhoQ"q[n#vLpg?jy>`s<Wcl.d3>PALYJ[tSZXhc?|?N=S^J0^RlZf8K:f?mFSc"n0lm`w>DN@;:rG0=["rzTT(Opk?6O}HNEYcgTP@hR=>TsK;<f]Te*nCqKRpTo2VpIOSI!+6W>k)7$5v%:#vXS^=M(qJYFR+j82YKu5YaZI*{Xz1IB^:M@=IHv
yl#HhmP|9;sbiw[b+z&^Jcx!C"(|$PL:y5eIHy(GVXQjsRN+z"WT;ln$,`qmvT
G"r@)>o7}#E');}elseif($_GET["file"]=="dark.css"){header("Content-Type: text/css; charset=utf-8");echo
decompress_string('#OsbOb3V?!K0U*,j#-4P2Bz+35Y(O]|GIGFDsyf"RV_CWG&(<hG7poe1|](vZ=6gKb*-e*bfu`XNvNZUFTxP<kqOjr%%43Ge]*BE&fsS#$XGQs=jy?$Jqw)[=$pZs!#`BwhTS`Hx]c/
gWB0SBBXi)^FyF(MQLF,

CntAU.ADCkT^/<4hx@Sg^
Q:{DP1JO0$3OTgwkiNq>)k;xr&Qh*bS(@Bze[?PjZu!*h&UmI7<lxWc9)SaQvxR#;%$<pQAd+6,HWq@]vu3^lY1Y-Ns9y3L5H!=QP`I(rW5Hmx2spr4^XPbOa]@XKH,y^@Lq?=.-z7}qzeIF=B7yM-[7f*y?wDLK<WkFEA"t,#vW6>r<#Kf"]LY,kcXWxcX43
Ass`W9ARbvKD)]-@s[:$!rwYav_$?oR*(xrD_R;EA_gOpnVg]m(S7@|g#&qK8`wv8>Ve+uJAe<BCTZ=x251_N$KrVP!Q@9e&?&z={f4CNVgErN_i?URd=Xht|Qr-%P%uCSWYu<D86`]A3;1;d$x"Gm))J17Q
ZpWmu{G[:S:^$855HJcKZKE;S1-dlyr~:<jt
vN|yIqN`"?)$N>~l|SM3|;g7*iHMqkDXK,u=-Hto:2;IM[pN!44bS5#B},0<$3}je*,c@B7eav8x71@N{#iT(Z;#k)kUdlPj<1JMoyDm5@QZU5N:f5nPG96r~P]]M=:)mv=gMBhrpK&S2geLF@mf&uke2lkXlf8RiG~[JJkKov&yU$W
^-NPh_0Dd/,;3Lh5Xqqi+oH&|*hdQ%wk_U3(QJAG!:|Lxc<M4!tXBPGbzHyeN$$4U![h!BOH|/uZL0S@0?`M=qbV;Bk,}@3+n@Eq"FY;GKX`tx."s9E7uY,[6Rh;.v
(<8kBLH"Ke-/4^wv
dI2k`b#;@i+L}<oMML3kc
T*|N]?c(A]J!zj7Z6v?+[v"xR^qVr&HXOk_>=2=n10?w,o5J{Y;tk.Fnt^[!s$xmrAHN.V+S6?wVou8,Nt:OJ3#T6');}elseif($_GET["file"]=="functions.js"){header("Content-Type: text/javascript; charset=utf-8");echo
decompress_string('.`KbOf{ZE1pK,o>-X]@k)$0L%iC"=R=Cn,_I(T,TOWm/15^<RWM%w"/K#t8pN!DGuXVym#Ad93,vty{UhAZa!G{,FM/-h`!]|b.]HUN3KF`WFLJ](Vws]k|G;f:ri
qw:a`?B_AqM
U*S_&?gH1:J`O<fAL?It1UF57]
6w#(v}E!c9F"59aJfLN
sX#Jw7&=
oe
G[KYvIZ}Pf@o=_"-xkQ|Uobyy;M*,
+oMyv!KSQhl;67=WyTYUQ}_NM1pD3x"
]/pjWEiohMD~[F_a^oM/*Ke*qUnf
t%kdn67o{#xBnkEj2YDWcIJG%UNiI;"e#CZF2qFq0$Q3e0AC5sQ:DY>ws
UP$n^5SK1Hn3K:T[1[`]JPZq.0He;-8.quj/8=!<Ri,@[1C#!5le.x`V#UgYTTVHj"Fl:#?K=pZS3InUE,zVOuZDX.|uZV:Ansz]G[7>bq7$Tr
L4!+<2biPW
S?KiAGcUABOm+)ab}j60>rN
|ldqtQ(JHq;j`e5@0bIn]nmeqAT^~A5:s8W1eBFU^HuW:eZk*gLx4=.<m6%*EBQ;N;JydXKWGK{Bao"V9KwxQMrJmw/uE_GXkjgcD7|Bz$![Q6.18-}1#Vy^ie|RPH,DRKVcYtt(|_D/g!G(Q%o"W^L<nOt[pe@y&FP5Sd9+VT@<`$d]Snj
v4}q+%M%BqQr4X~7Q%TRmYNohL7@Xg!TdfVWDf<x;&>vhX&%i)3cNZs(d,}!{_hgC^6/WQ)B6O6*(`,Ax8w22f|Yb(tB};K/nk@sGtxU?*uNhOP/YHWtRUWd|Q3Z}bhrWc^#=54Y@kGFS
sMZ@e$If8U^F@3hA4WaX$Fem&w7#jD~MbXfE6DaZy4cV
`]#r_YGgtyM/!ecgs|/B!:T"%7fWe.yMnW72Rh[%rC"RJQe~P//
LJ8.#6wpwfAO7rv0x0,uPK?K^[)?<86C;evKP7BbJq/hBGe6C$?1%$A"pv4<R.=IK?n_%QF|B0a`QyxKij@ROy.)xgm4DnSL;p1rs;7v:<j
:R&6,m
N1(m<q[b;#
VP0X@`y[UY*"Z}$!:1"YS-ZU9y&riZ+Sc^K)#{gzEUD"fo_Nq*]p]{n.>61,Us[FW6-wPya3$D52-TW)]}S#lUvfgpmrl&]HT8Oj;R5ME>-eBTD_lo1>@!OIwjF%(dX#TKHVF;PNuZBcp]IG?!I~>Di7
x2ZS9?cRKd^
kB5TGUC!Dnal3u2Y<Z7-B/-"-fY1DbVJwc/3j"rP,8[v{HBMaSrdN8i$M"]aCiLObu*C{rThCEwK4cOmkr;)s.{gip(E>yZ`wM"Layp6)cM]<Qj<V8Ht;xWd;JC6BT9^~ni?k$%#m[Z!R5J(K]o[pB?nCbCoD?6hr>"t}[aj}U"E5Mi%~W/T68Gaq+exVe(f<SM=]a&Zu2>+9qB]8eWUh^J@h-D5SBBIrTU-yeXhu,b84?D[7&D:QtB_E
c65Ksh2JJ2}L$K+#9Vzcvts`:vNKks
:D<(Cs:b46w9J]OA+,ctC-Q)9It<_^20k]YP8g3hN#+h%CREi+wLiK#SBhKvEU<__x4fFH=_sRLbjq)wsZa/&8#fWbTUH*/,&Za((`lK7`O|]ss4eGk*8F4Bs<(NfXL}.#q%(R=1H85Hd1a>({vJ/;[:bsr;4f$1TLwG3+aDH[gO0>u*2VTzSaLCi/tNKa!<KWK]jjp(8+>XS%Rhd{q2q$n`S8-3!KS%k}U=ucx6W9D#)5gRnf$9gP9/!A_0ETvOt+PZQQ.-e.%WC%QmF3f+:u;"uN,kt
"R24GA@fU$SzUcU!Im7mg<^t*q$ot$)Z55pe>Ou*SqH_MDA",+/LsCqylr>.9$Za$a5AK3QS=tA>(#c<>k$$?L]2Jm/(;+hUOI554-WEJ]-FY_1yhaTG0eJ%s0"+`R9uvL%Hd0Jiv1t<o
Pdurh@jR,j=KXS0)^f2*CpqhbOjZ3hqGF~!}d2qa@6r&wl3"Dpsca1iATYy:utA_T"k!gzFZLjmldoA}cNKy,ps5=71Xd`81y(3)+q(*qu-g`yB>bGlJi;lIfLiwEyc"KqupK/2RS?J_G(
gMnS
MOF$cJJ<_Le2ZBf{DeOG&sm-C5qlH^&f?OxOurD~w]]SIu=y;C^_UF0T%tAjCig7L{WQZtUF[Tg@=/H<L8,N;FB,9G%PP0]4IX4=;[!2o7;-vU:kKCj{x"`)%*2N@DAa*]Oz8C(0U=,BT"M!rf]!ODl?^nJ`PI(v/jv.sYJ0076icHqJHH!)_h;79:TbgG0nT-OwHc?itNe|T>AGSEpK`.Pm-#Su=K$(<BQPKpsCQ/"]FKW6uYLF>t]9OWauAV@`EEOJ<)M[q_IJ"_Q~hf>^CcTGN[4L9[7SFm0C
TfAeK?Je8m=*1v>vi]c@;tSA]C(5sw1=~^wRjg;
]v`,Fc+CJNq(v6x0D%vHR`dZb"Sr=:f_[+~7PRb-C6i=w14/-o#Q,w@$!6ZZ4?QWGNeIT.h6&*D1&VIx=xH`l5>qvr`n3u_/.O)W;OJeP=N_";=0UI8dl%]S_C4*-cKtr+#b&d<*
5M^X&H+`oFHtjjKn;sv47?H1cRYyG~oyv(C&`wy3cWj:xeg}Tvtc^r(udwTT:7$,X.I3O&:26d7XHjyMYN5b=O""v:SDS&l{8$-PD!.>IG=Z>Z
qRn"_%O_72Kne6O6=NJXO5(R.wC"hn$M#N/aUEzIg$wkVag]Q[RfS2p&V-}=8QO$]
*dM-5eCLs8R1s$I7:q*
_MrO`76[)KPa*FG*v.8`K
}t
wUiu@P%G$?@f^$<!]klvrFK3>x2G9s@;%8G#MT-:9q/6bc,y<}Iyn3_;j:!wJo(~U1rV0L_X#A.^WQUb0u#w:37~!U>D8&2`h{Sb4oTkS(=X2e/{Uw7dg]%Ch8,05w#_/fnAYEeG$&PU:drU

uE`0sLqLY+T^[A%<HWgTHrpo,~tv11-1<dseM`Au^!/)1Z,wlx/H(]vN>ER]p].-Vsq-h=&;4`G$fTUb*MFkcj[=>oQn__-=wm3_wzArI:_y:XCo!TPt]?DMqLSc@92{2Z^.a84Z*p`r,~"dY1UG3-XN$@^U$+W+kWeO?9L{,n8HmmA>D1.*:..-ecZ!Dk1X[rFcd:YZXv[>I{x43kgAW/tHqYTvc~R7D-754)xBS5^pG!D_rNDVDA9=TbHN.I2Mus6x!t4K>[ZTSsv#p:6>3Dj"`I2d$G711xopZ~?a,v[27!fUUcXpl9QRiUt%7].G<~all
/&/rq8TV?r.iU`[%n
]vhrxD_?vkN=QTQ09&E49LY]MMN6-Po1*7#qk8<}ok]oUp57H1Gdz"@7%?aGluB2=Z!-eOH:t02@iEO&2y+w=>"%$i3Ccd&Gk:p(=_Zfwcb^F"xdA!RTRE@=;306-O#I>zbx0h>%pYVU5Y9guH-/-M+q2`hg!S2YJTrX;1.6];8{>R;@.7MEb_NSG=tcy#1$=4_`P1?fV~[,GSR
vlYJBV3B*qB%MCDHrjbk1GfF</)f4Ge!.mB&
kpZ)x"1C
W:1"YSYp"?k9[uS&?"NV3ZkiqoYtk|#d-3GD3iVxN!jRCf(tZnT%Sb2(6J3DG~E5L6er:35(o6Y-
<Vx^8xI>H$?3@2FDXYP6^i!:_SNEXK[xzQ.JUj}M@9-<w2Az!MbyVmba}qBawd>G)NXoN75c(o
oh9*RnCDPZRA>tahz)SJ(mz&y:w>urz(bgJ(gKO0?2V=u%[k4~3WrQb=>V1DVdVk`YF>QLc-]t.J=:;=uw>G8uk@Q1O+f9IiEObuqJ@.]l,Ld(n$hB6ziNJ1J#@+TlwN%_4COFbl)J)#`=r2l[WfqHUK6!e42h-VQ99p)*QaJ*P[m7tJGBIjr@)qLQN&5Ty*b"uFAb8ETe-O@C06[?r<!^x|?.l7VI^qhEn
eponyJ]+4+L*L{pwB>/}QP_&Q*p)Ly)r.8cOlZ8!?NLht~/}]JZm*-nIBDqtCj*6;-6Vn<B[k__`!l2{O*SH,z=wVJn$Btn=#wsK@lcN0tDBh$&;Kh4o[,Y~khX#c&q6wWH"kAqC
BHjhfNDLm`{E3YAb~2c/EgStgi?c@coH-+$"-
t25<SLrEo/8_D.p,yp+/^,Qs.G,TL#<dS]JPD:2pPWS!O:=Fsg{lAjA_QJM+2W)#(](;KoYJGq3NOU9>VgZJpg$0WSDX0"T*nS[P5w0&O"X%ES)nb*bEgs6:K>=$}IcK4K)LN$DgJl.;ial%R!A+|q1j[W0/LJ19j=;BmyimQ8EH#AE`<c])
J`cX4Bma=XkAhx+?&%`i5>SI,s"cuL=0-!l0D;Jn6UaK=3bpAyWfMi^0Uw15-sF}W[Q3M^w:(67X+cHIvzg:J
*%]hqpr~p74bS)_FKce`7"9gh
XVhl[Ay3PR=vq-4>`zl%B"=Q=ok)Q)
Ly?pfjZ
EMbN|M0Ky%k:qXtRMXgf3ULVO@rYTqDJg;%f.+/BmkRIA@O)ex"Oi<Fwd?SEAHwo|AZ9-mm]]O)<H`~ZkT8Q%#TfUd)<KqBCo!uSVu[T(7sP{Rv%dt;rlOa1]<s./j@JY2?,?iw&buH<"vOUi_0M*++r=xW40*r+?&8f
g$r3?91C3wgrQ/No_*UsD=#hnr&8rS>$1|=qY1G#>1..GyPZ!;RiCbb)*oJ^EmaV)G_)
}AM?_,,w/;=tYa+%G9:()=_M)ZXu{5LF5Qt)=!yL1+?&5et,)&?_C?ektwnAWxEdAlHAv8^K^K|Mwr,4=W|xd0[]A&|EYeDN/kh)hK"u."(n-;a1J#]R&N}umep@&1pl:WS2aV;#/j,D&[TtRwDN^0#/.[?;rp-jR*|b">t_ADgOQ4ZtVO9AZR2iUXm!@=KXbu}Sci;.EefV>Jz.^h&t_l[j7YW0rhFxd
_#lR}y&qr.Y`
E46<6d,``8<TnBWJt98P:~ZFJ/I]E
e}TUAe7j#1F&69@}E-Yr<^hHT$r7pt
c3%+eyI7r0lW2=*k%Da1TGVyag;]>M0Gq=pxgDtF+AjM}PV/OCRk!Gz+/gl@vJnr[^5S)U+$I>A-LgzO
VzD,rj0P,F1FpoS|[BAkGg;Z"@S{0st@LzwDWb%VJXnS/2wxl`v*h<d4s@l37tvM`gC-[98k9j0Jfl.&
ry.FUh
g?`w89s02g!nQ8@B>M4wt~avGdY"iRq,GJMP"?/abJL4q1J?1}h>sw!*!le[d8yXPsEVHSS9MJ@ECvG_"xjHRAiDi^dq/AV$FQX+=.c,T%Nw8}-jK"Dad!.`M2V,!P4;mL_eN]49wp7Mb)R|j%bTW!k:7sx"_^3Yxo=;)Esf6Sg
IBXPD|T43)s|`M`
u@A/pGf#`!8Yb~t*A5[`jz=K@po/nx&/VTJXtzG%jHV++/r*S]_~J
eBdlaGkZR*;(KI/ND?2`Y{8]foF|vil.peHFRs`l:h3;fGv3C=K/OFskxyXr+ZTfx:n1sO2,tvrmP$,muy%+,H?&%U63Tr5%_u:SR<*e$[4k-oiz8.tCDoa4d#ty(+GzS:L&Vu?I]h69RQ@/=I]Hqd,sK"Jk5&9|T&K"26M-@D[FhzSz,u-)B,YBXXvknNgqipp,@qJrk/&cx#6e*35)a4xJZZ(*8SPuQdmFjl
!rAfC,u/HR3.If^+,:Qyt[rip:ZVTQXRh_mO-$*;"7kkVEHbrx
y&c/R6*(*]-86lU{p<=2MD3@j;S5bNk<mRNJ
b8E!D)eY?nTUYc
yBRmv>.0Gi>]/X+=y^w6Ij88`idp;TuEZ>Gedi-al?Y
t}Du7}a[esmx6i+COVJZVRccYvTvf7*|D[4&(gG)%+]tV~y6vJu)9`h2<5sXQW_r7l[;D>T@EF^wnm8SU[X2j[uBnR8mszZzX|$C0;CjD0c*lu`jHeYKZ|F9XHU9$(a=;i2gy]J:DbEm@.GAu0>,cm.b.cU@6j4w:TEt#Y>Eo)r}q]WX?];B"+XQWH<F/+fCm~_ZP|Q=k|bBG4&Qd5+H;+bohtZ3/bu_
pakW6wn
~Ck!MlUpHY%2Wid8W^)p-b7,+bTN/C3ynpo7*d
P<I|ND"ENIa`"LrZ)6c)[r`w<}*jAVLSrUjP"DMJpuvpjmGR?IgWA;gmq*0lcd5`1a?1J|vxN?$%:n!:]oecx/Bw
iSY]kleh?-vD8ZY8:yY8%EjaW51]_7"Pf7?6%:Vd1_}])Qpc_%j,2L<D5@hX@=6Z9s.Z4-xr#t
rW5jMfj)JONT/A6L""o{#1;zg6cg">"Q+O8[N3/okIZ8<*-2o]w~xk3xA&oUJcP6v$t&aSy<W?U$2:
fIW&o0d;;mWs*Qp1:2b!NdQN)M9v9=-slx/BUgSfZm-`J*z?>^mGwSH^eC=^u5u1RUcDM?>&[hoUZjPNB
A^St:/N;`>&^aBE:I%|L
3iL1wAbpfRwHRefVr0y/_4y^x<p69il?$zY.kEH1r4-jY_@Q6c,k<jX&&nWjYD%`,8L>ZX]JO:E{"$&}cs^~OCNLrOw7g,5N6"e[yzl2%-)u#S-l^Ca|f_%...]eE_f(8AaHa@((U8ekDP:LVR(bdIoes^<a[[]}ZUEDy,[_V[I}GM.+"+Ze%<2k:
89X9bZRn"oP[-KJuN
@W="u3t2Ec>W`^3cd|Rm.&>uGGq}h~wK>j>1YNKWI~N6%^r}Ya39<Nf+Ec[s-v:rwp]`Dd]1QlxMIfCh]6KPmU,3;B?|PD&Pi$2#MKV2XJPRD^S,XGBF*|o=*Om5U,*?s?RZby?[Jk&SwOP1Fu^_maN0]/h(]h3"*)!W+wI>Fy0PN.b8!wB|sUni71-,;-#vi^Y3QN@Ou*#/Y7ePQ(%e!}j<W5;dFJ-2qFKV=g9^phX!ZD5
9Kc;a7P%QVE,FTNEa5+!V?/je4m>09</aUdzI0)X%J?UpMA}7o/VR$/}`<
vQPh_tIppyw$y"avR4aKE7;(uP,dF_.[?;Mop*Me/dnPfk~fckQ,*I*&{Ee2;ZaIqIb0j/A2sG;<5L&/Qk_E
]=gI<^33d`93&=+P31AS_L_/rBE-vaT1/_.|!+4/!ecL;%L%G@i4NPgnFhkIGw@@&qe:cvS9rE-vcoxdY::[1K6YCDTG.{){"f9b!TtmGu6"qdPg4z"+wcGk9?L;6K:$1H#~&2p/d+w3g=DQe/=pg8d;)Q,"8gaQxuDF&M]y@;)K?bXltVNj_{yn6M[;RT:l(%nhNUQ/y
@_hJ8R7)
vk,+7-P_13#+h[(IYRlq#UXl<&wMXM[r%LqWO${i+ti:UYm8.D^
*_l?{Mq2}.|fW0yXdb`TnA$S!:lD;i7!G[ux:SgP5y!XA;;M8s?BHg-T2?xY^,"h*AKlnC;wfKh$
Urm$
@nVC|j%T?f-DrQfl?(bU$nvRf4j-lo7@c&^jWNw6vv/Gb+;([dN
Fl7#d_zivB2m;1!p51R,0mgPJN?=V^e-?Aod@V*8S(mgG
z=laA"1LuDFw_Kwl;FB:)lsWgh$^89]rz?SVD!}rxO;etY"`;.WJg:SDu;e&EQqTK/!iDj4j51Pow":-2+)a6:B.6E.$4>xk:_TnjFrUFEvU%N"0QZAMR2nn+VaLp<P)N/4G7cyM&trSH*_P&fg[4#dPtu$9hs``bw5w/dfIKqAlfHo4e"Du
OG#
DWyiF*v7pn/sDS%l]o"3Us)W%sA:%2QRP$Rw@@295Z-A<)]MV%=)[l-v;~(eJ<MGy-O0<N"L=JbN!*D!=rf:MMX)>5k+0cetuRrv@cQ1RMa]Rp4Fo9Ku7Voq<&vrVKZ.ZZ+Ur_5iB{2X.9&`6FkLNf<r8*^(H8e6-Gqh:,8hSfR=;q&CpM)t_T@P.vZ.E4:6S:t;n&ep2B*-.ZnVPlp
A]mtI)_K^dAY`v<db6M0md^~+/pyb"yFn"H+((W5]]mM_pH`4`"h>:-bVF-7g(q!lzevI!b++.%hyHM_stYJ2|M=]_9ZP]NckE6X.h4^$rlQu)^l@s/G
t$B1(8-V%j<AO8@OVNF$n=(<9=7u*g`^_#NMO`_3662BsuQ,#/w(/1DL/,<INp5M8w<Rr98hCTmwe;Hk$0%VBT9bUM9x75
-{Rz-_+7>T0h.mZgjuuu
HjL`S?mwc]S!4,dh`PA?8,eI3EH8bl)R-BddMF5tQUXG?oUOsYRWQ0~Dp?k[sRuod@,MWITH|#2dm#K$(_zk/mLI1lL]tWcKJ,h/]Ur5AMU_c]/<%j[yesI;JT=l(gtiejW,Cp;e8SOh``u"AopkEvAuH2CG[L3!zwMf9,{gXW4pK3.k6FnnPYLRC[304u3sJ-&]`C6$@XQn8U&/y`=m
a&k>%Nr+@1#y4Goga<*(4CYg%N)(a+YKf>&{YvW{J?M#(8U
@4GqS=r&d4,NDP;N(Tv:Qosj67Jt1
/3GtfFru4AZuo0^Zi4lUi]"41kR47)Cm#K3m,|uY2OaxAwOFJ#(mf2QWbh)jh//bk:e[?3eGYosa^pggHrg9*37UDZkjqtYBPG_KVr)9[`dFiDm:Q@@vo}!6
*YJ^!bRg?urq}BWTE>Ou&ksqWdPCUG*3jAIohfr4>73P<J8leqQRn+88pQuZJAx3,GV--fQYF]#B.fD.s"7D-SqC/D(JqE8wD(<Q?[ryMfw1edY+-d#V0$,v7O$TeuM4^Q83T0R]GKx`}LjKTi@G$J%kpnl
mi)N8P<qR@@91?)fqYXid[j7h_<0y*S:G"g],,C?F/2R4S-^pa"HYI%aohq#BuFgJ0C#@_Pg<=y@OaE]Z^R#XyT6;<xWJmOR>6Vw~M9mznm7<D6-Qh*3],#-=WD,NP@jwn
Aw:V,
rBrmj(Y#+jRI2Os[XBSK,%^QbJ3{lD6eX?bGn#vmOIrWP_bqfv&NsMcbk`R"612/@5c`&IFAhQPxiv*B&j2%B8pj(7`6Qw_AeRR8DFkpb>Fv;ykB9xkU9%%TOEBduikX?L-y28akB3r>2/$^o%*t+$I,9U$pA5Ffn8C$Uk&(.m0R5$k+P<R_=~"Tn26q/~kwggk;1)
TmNEl*V@Ww~#GUn0n^qA!_36DPUt:p@EnqhyBEguhBiyvS.SJqA6]$?K^YE
qP?,#d08Hg0/gMWFv=)RD/jMz=e!1>dWQ%|)w.,y-@`d)87kUE3@{q*-:3bbV7z-"a?U+$tv3W
=8MORaImViX6#rsBFD;yF`,_4&(.Bn,X10(rV?Ti;;$AE(P
bbb)9LL{xlIgT2"l29d[3+7=b!8$gC<FFXS7n.Y!?&7T4Vv"r9u-0*#/6=M|.t`1+l#R&^bgN!^cXCM0?9;Q&N>mU8<QLgv8JPughJu72$3JZXVD:4q<hWCTe5ss77iS#9(iHX<T%;9$adkliCqX`g"^fg2#ay&AP1o}U8wkBY3y@{+pv?:@:$wpl>*bTd+zs(f[KV9XjKIlwi<Yf#[.HPGTJ@w@q4(/918BRdXOiF(x;Eh#Yjk.N8<FTj;W^kKZ&qpf7Ub|yq6#N$ROmt;P]+$WSRBlAZb2O(]
(13Q/:&JTShlUcG7r.F+T/@2_p)B(),mN_qPi/jmEK*Bv|TT?JUAc6u.WAB"$sI7rUTc+S&>*&*B2hruF[JK$T[6,%Rh!nd*xay7@F3lTW&udA#t%P=]D%^s*}!mQAUbw.mp7V)Oh+0=^+3a/XJeJ90Ge&1nm3&Mea1eZv<,VkK!viP/>An7k.hi&d)!w.h;C
U(RHf3x9B6!H)F<P>XpYQYfjl;dQb,4iVMSi&=ScO-Ez!#G&X1KI
cTr1d3(+zH(R!i7M/&gl"6NenV>nl(15?Z;[O1Uwh[;PD?QNhyIlR<%T*^e_j"H2|@A_"
b/@PU8Ud[Y3#`^*9"fxn+.)(&W)XhQ@[olSA@TeSm;j3CIYe&,jO!H@TPi_fqYA7)XqlTU4"4I?"&;`v{d^gzmFAI$eag8D6Pd9(7]Tn`-6)>2ZV<JPU(J,=cq[5:v5t)lYT;9s.m;rBtlWh^8.320qW@=r.Dy5cuY$$6^b.GbZg$8tM+pS2ZwM"n
Nlsi1+_(j/uK7I-f2Kp&wITWT"09e6C9ZPIm-g1@2LA:eW6kvIlH~Xej03f"74c]3FoP}&M61P<H4jKGCu
N2
8x"*z:R#K`tC,:Iqx`AEg%H
}/.eY.fz%e+SlQ>/^9fJi77Y{SE"UDCWr/t$|mdu]UOr:QPWb
3w.d$V%sAyd7jxc)o9`mU6r0>X
sLlVl8O2+jmnwemb*;I)3K-?]Y3Z5l*=mj*
p!V}:L2O7t%A-Fl.uJY;ni9r
17&<qwAv0J.Q]6~;WhZ5j)_qpdj1Qk*WyrsJ!b0=Ny5#T>)"/o&d$:e!G^u.ZA7dhv%-ADLi-R5eJX
P!PhOUdu3B<V-&RNYv=ORKr^3{Ny=`fQ
4M"]s0S:p04?jZ,q>@g#gX
jB-(wDi}>wC#f$
hx5>GW24a>Y8gkid8cKT|1mlNnXoehK&uF;d7%{fh(pgrmWj=Ndl,KSu*;^M9S)2(sA%CI;("9IVD"^BPE@7jH=N^+Y(q<
aP`|VR6(3WaBgFsH&<_LT9o?%E>)Db5O*xgcfgME"^pP&uQK.O#c$Yo5dsC!QLm;nlq,T
eC
}AgPtJx9#;bmh;1%MOKrPw}Vz]QZIw94knL*"PRVGMn]tW+
@fXD}$Y[1M}WMnYj.e&tR"S:7
PSOsy&:X66ET?RjTIRyr)gw"+Udc{9HZm!w"&X5nxkuZ.Lt^_EpF$oCDiJ{:mE9s!p&R]j:ukDRS`GFZssEDxgx1
?d#;CYs,#knnP(08BrT|qF_)gVyuQh"tbdjWUcwvgWWl0-mD;8${r@1%D}/]S;H[
2FwO6_s=E--QO4"W$*jAQlvuBT(a[M1dE)SPL0P4e.)3B!h*(h_L&D.`FVCDa7,/|MgmVT[AlLi@3SIt(%&c;WRCB
Q5"ROcEd:V3jn$6?0L4wD&=;w(Z>jo7M0ytlL*K[_v#4MZvkLLK4p)f^xYUym+LyFok7+.<`B1]u)-E/UKUH]#hNAYiL"Q,esET
@n;qN.r[$:XJ5+_eBK)"%f+kz9&]ij&a"+/
iaaamkiVY7*Pfb?Z%<_UQEYG:U9bSAo]j
XH(VFAz8nF_p0hOhbc*li`R<6BX%_K1A0k4+fv@/5#{(K[S8(<:).H|(]$37laMR`jp#2qH"eK1i0r96LP|wygu>i]M":d?
$MGP}pjqtIe_O>DP)h
+;83<,ypEIFDmn5J`%+Iby5TGb`ZKP
4M:1d4PilhVWa1PuyZ,(K]p98Vb(<TlT_N[a_i"%P1on%dA"*NjT_<8O&4kN(A7S8k,"xM-iANg3d=,m6jwbEDHdeqk19T8xNjeSzZb<A-@R)ci#EqP:r%R9Zs2W2BsL:LEw<7_R|
(W
)K7N="O,WHXw"G=W2"Y4tg.)jny$"2l)$2vlti@UYUr^7&MY?8F`F>R.)7V}4;FRR8.q^~aCsVxRg2"i4XZ[;%+/cXXJ;eH8Sxfxz&1F$Xth"/l
$O6473dwuF6>r:Jv=pA{Hz%tDbWX?#:rQ[Br7OV33|.+[>ghp{(,ycdw6v!Tq$isB0s*F3P119m+w.73vG/-rF,h:t>7lvf9"7kWd+D+JyrE<

`MAM6&VTLV#?>B?m2ILS$]BtB&g^~.,q9FK5G9!f)%@h0vL,7WVWdN~U:y.;P/a?[;riY_s?"B~vX]g!-Db*+uwLg]Jo(cLEfL{Jyc$a#1jG%ZP9/0x2k]TtVtJo,E4(Uv-Dn[W<.^Wi3Xh#&a^MudzX-8WMVa{tQH<t6VSquG0Vnw0@G@dNj<;EbdSjKKI*O)+kr1J
wu~53C.Q"Xj]ff*3zc!T!<$+~B!W=MZ_&;"Mgj;2@EzmNq}VzX-&qk2kPw"nrP`LInha
H54{rGEcfe,lGQe"obG@1~$fuc5@X84xbkx**VP[&05/GN]g6kVNxRqYR2^{@@.;vUF;C-Cc7e%$Cu/06bOf1|&denB<b@E_0`q|tE;|)c.vjh=dV~tmCOXgff=.u+^SDauS/6FZdIr|.nNd-<wW$12,
K.,rl7^?HrOWJn0G2_Y57:xxR4IT2d$a-4;G`wQ%5/_P3MSyMN2uTfh8DL5"f8;!N"N(Kf_53odj*qm*j_Ho9e%Z`H])k:A9!]["J1VnF[m,id:S)(aG.$7V&Ywq"Ci)Oo6wD.nOBK|N!A0JaP}[4g5ol0I8<4O]#nH&%vz_yJ7P1k[5x6uK*WHH*BW2V[O05PRQVOt;)c&b9K=xx3X$iE|F;9bsbhw9(6an%n0o".2rz^>$Kq[r(4z*?]~k}wa#"%bCeWrl7,9qRC|6Jw1=j!?94i32%q}J
.l1yv(sCUXb^->[GbpMqq+93?H".K&![.PQ9elQDQLm:=4doIQal`UHN_XMat+E2eo6(G9O6gHa!iD?pG!buPcK]/M*VqR=OKJ:f,g9>kpMb"%ufov(cmBEkOG`4bn`#t/sCQ./$42F9T"NuO:,t$EmCM)_9FR/$K3eS"aQiJOjIBhO`4n?;[qD4eF/MK`M138LB-dCr)"Z_YgILCdYD].eive7A^<A$ID@9fc:%A)ca^d"06-RcIDCw^8vvwjmXmiU@PIP5lx9~($L=8k,rXc]EOC+H):58BEP8jc7UNZ"gUpMs`k,"A5c{)clu6z2p@+"X+!C]2{
#Fk1=mMqhrIgtb@J64HemYlkFg:j+1!9=b8TCso_PA^!OuQkO_/EO$b-!NGb_23G1Xi06k`HfZgdk#08*ZkW3XkpVn
pY/0:?Xvioy_P{N2vH^H"G1fjkZEX[L@2->1tKw@B8[
O(y@TTouVK>1BF3QCe/HtYUcU9jRB&e]47,c6gJHp%0(kT64=sm|ui%>oW*?],5>CZn=f
Fl&g$Ul{%rtDr,0d#r1$L/j}/R2xiz!yty.2/q`pVzmnsQ:rqQ${NzXaE~LK_(P)lQD3NhO*9e)7[~sijiWn#+Wm=h]U<%-j)*60GlK`0n7h/}60$a62tg=h!"ekw35]C/^3aqXPRJ3}[VggSxEK;%0]XMdSiU,4N3tgX{^Iu$]@a`NX(75zc09U#>3-sB/y,i.S%2B;83=+,,^w4^xfK%C<xl,7[pr-w0>at)yJn4KnK<cpA>S>Tv*P-rv|.!S{!(8BNTLtaawG1jPYd$g@6SYd8Hs~JL!D,enT*!#%gvX/p#[:-)+;DBFJU"O=laXprhL4KLE(W$tZMBMZ:JU#fn/`
h
]8<oKNjonI}-Jh{;P!qa*49Ze1{:64.0IM~PW`0:3)l6<ow2wA9xQKG3"7nYFGEBpK*V~"nPj4PP%[$D~pzRy^XS{b~"X
c^
@WC{!76ve:7tsOT,BYF%q=jjT+HA95d=Z{Lgr)@UpcM<;~f%=Fc)swJ[Z{%@:J.qJ
x]:uL(!lDof,c_->GxBtKJOiyG^=DcE`x`%Ay&s`[8w:u~,iuwv]O,y_/R:P7HR5FgO$G;8eaQRRy)Ue=~w{+)l%7}S)%_$xaNPah+yZYOuNdXvbK]nYOkO1Y0Y|L(
WNd@S`LG8LEl9mJ46[Yu-eMuZrM6/8
T6<EMKXt#`1ODsl=AvoCFpvU9A
)0kpd`RiL,WsBUF2G;Y!;dK7uI?6.4H6B6W6Z*<-W=!89Q1S>b6g3B,<TRO@V3=;MDp[/FUA7)e.>n:T]PnP7EXtZeft/!VZ@0c)wFAPg:=r=GqxC8)d)rE0*:Jqu?=S"v+H7&Ol3b{6x,{
&xW8f`b-Caj3d[g:TUhR1soFAE6NRLNcDV<tTa7bKi<>$E)hyyKo{OPkL%ODHZ&"9.,<
gWwGm#F<*pV~lUi6;!N;v1Hajk
.nh.56G35[.(=,@lJYcuM_eP01Y$dcm
=a&BqC]0N4lTSuT$`)4PmB
yDYwO~<o1Jjb<]$kYPlba?,yj93f-(yYAQ(U`bU45pn}_XxZrJlgK.`
dw/bSmN-7hYeV$gInZ+hD%t:>?1NlKj,M{
&&JaTs5+>bW%d.aD4P^(y0mm+NFWg@J&?gjh;^Q]Q:bXbrnI:i/w+h="i8jn^cJM!=j7gEA?tg3):*i^?qk5H/fPpOIZp/F@u(j9<hyXirGO=l0sW+L$7,/83x+;}vjYQ%UZ|4)y%;uWIW
31FDspcf(~b^lw+uil@(5S",We7Q</iu^fBjfm3ek~2u
O.*GLRG:c^Pp3c71d2zI>VryCK
I:S=(hran
5^4]C@;tv7**66"(51vfv~:eq[_rD6BU[ai)9GcUG.:B!#+pR``D9GR!%g1EmC1m#*(;P9tK+eEj>#Z"g}KH4I7;K%V}x0L<?nLF30RfGYHs4L>hi}v::3!DcHGQX7
h#@PN
M$xSE<1;^&@hPsqOQ`4#}/)9Hp-WzqN0{(84y^%fv);pZ$U+B*V=eODcUI]C3/A+SBUEOwf_1T@bCR)=vP6,.iG&BwcUM<=HoMkXU*S4H3u8K[c7%RTQIV2DDRqP!$bUH,yOmd:Re<._)[Ss-F?x;j$^Gd&L2oGsg>WQLG?%4$GOP#jnU2,rzb0er5F9iQ%yGk)"C3bOWI+w,jCQa_B^XC(Bs*6*2*632cxR<bmpNq6_;Pa#L4?0Z?k1mG.HC$l5cOTnXa-AD=(QLirL<lFYhh%!PJadRrOlW+z(5jCod5DMHK<=MN+;M#;9ej_PPk4L[*DD=Dp[e/4g|!Po%0WgNl$"`W?8XnNNyav1)"in,5$Pm%J)JSVJG+ch@0$ygU.gZMEAfeQ%3&)s%jrAf/=0a$wIT$;-IdU3<-$W5TF.sx."DI>oSF"cfyxTqwM;{iXaw#OefmPikVuXpE.YK0URJ*HH,Y63SxZJE:KX+`^0MKPP;N/tLbgZFs~wu+Fg-_(O-J=kvI+m?vP,GYBb)C6(jb?t0z"scqAGw.CB)Y.x_r*V}Cjy"wUq,En!K,uuy8{<WngI}uE=oMi-`Rgp+g?
peC^r!$kT,=tnF/2Xob5dJqhy7KEuSg"hH&=aN<=L@=F5id!qMX@p#[MwS;M.5(AX&{xFE:jS;>7^/^aTTQZu6D0(q,Fa_{o(iQ7`d|&Tsu`>_nMUT`0}+&b(@[WC-JD@PolootiI=**+O7hvZ#"vn2S4tuCH5E6Yi@u#Eyd?<oSqn3a7@q!8ng
P+rM`*abgsnT7DK*;rSN)gKp>7rLBf~H"%m+S@kR}>{S#Y1^uKAov,|,Xd2J>;rBj7%+t<is3r(2I[Qs)B<V1sN5x?g[0p}":)bocTksj?dnIIY
%U/Q*C2F?qOWc=)GK5o:>ghX**zyHQ2M&u*)gmTEvb@9p0aWFvF72l7)8^=CW3^.6Hn<YcM]kW2DKsn-&M!a&-ysJ1,ZpG4xK2bO|F3O.K/s<LJ^AD``0f2*Gb)aMC/i<PBB0UB9DA0oZH7pQ29Wy]JwPH&f~W+qo[G2c%iM)yIoKv=;u8{6,[h;i`KCTXt*n${NM[o*8h<fHZoqF+rF.Jc?,/AZyibi4X+Srda&>hop/d;IM/AhH#g3F?<V80oy6#CVNx)Dici!KGz*F)5]H@W;xU^K{A*jX;-%1$@?9r^vu(H(wtxsDYF*CpL7J(>wjPZxV=pU&I$s|wsjii(2Z:F<b#@1v9H<PhAj21Bh|GWjw$[ey>"EQ.qj:Xx0
u)=Mynm6VbBa,X2uZ;6UHQ-)1;
l;gHN=DnkrY
$;Y`Pg+,`Txic0IPMW_@KBSC|u-[./gr{OpJG3eS5V]I/lJH
=-dI>ue|yHL?4g*;IfOoZ,Ex/TVrohCyN`T8@ItV%P[^.=)s6.x(W#$WP?OcRhpwu<;T*,((P46b=2"E:t0iBzS{j*+)X?itOz[d^0oo[k6,$YQ+,CVA*b**m0!fPzVC#g1Z3a&j`qm+:o.Kha/yK-N8dvnOCRKQ`1@5e2;pql)wd{r2Luc)_ym(Qdkhjl4cU,HamJ.6a:80oiZ/ktRW^8,/4]*4%+=GiC`r
FoTe`A8HxJES)WODR;"N;Ma*)1LC,f#$Z2x;lj~Rx>dE-(beTP^C.K~;JdeYlK~D/pS5#6w"E7
(R/I/BK:NT7)u;55Io!m;,=lP3JayCGwTyrqIHXj&/g]QkJ++/T*N`R`.9O])z)NV5,n.K4tj@(B9Jf@I7#5$u+p:rZL723D:(B>u]S5Tb$fHKN
!X3}8R.L!&AjM3]HkU/XA/(cD^TI8L9Nqjl%uXok*_+ji./zN1&xg8OSx1r{`otT]rE`@2kJ0G:Pi$6&3CaaxI>O#_#)1x1?"`;gi3uBDy"
(<UU_0m
ay"%&Zd=KNY5&#RqU,mUH/>J"spKITD)1El3e|%+2f
X3AmzcS;GE>HtdEg)sz?
Rag(
:8}Agx=HFoai/,"^zLC45b&fd4qv%C]rp5kQORnJwbx#M=I]DY^USrr:zE<%
=ikMm{0"r2uEMf-k"V4Ln9%<Tl2`=rQJV;!"Z1xx4Rj[)8*K(hEM>~#1hFl2TC&?<Ny
s&T.c-7(!M"g6-X2pvU2u}eWS&*x+ZS0`g6)KJ/_hDy3+,M4&vyKlE:4.6xOZ+4KL5w4OQIY){SLYpCeB<5ew>>1Gu1
B$IZI7/==v>$D^x[o{7%,H^+q`$+.B?i&*]T`+NQf]*RnTKsC"v"h)i4oOj;2o+`M:IJ.{tQkp%cy&-E%~6tPGG<*5R*K@DDNQ2q6qws)ia?Q665p_VPweA{U:5B&Bm0M=AuE26@UoduGj2aSbTxyz*XtSRLa!K=8eL;]rTa`bx^=4_4!IA[o=S;Uu@lxdohs3)Bt*&F[_iOaWophtG/^
*@kv.:$~t_fx&D[1+G6.F*xESdc6l4E[,l"rw[/rqi
LWXg.ZKogla^TAPa%I2l"UpvofL-*K5RWl6O!6{T(0}s<Sg8Uq66Cc/+a[CTQ3s;:8gBL/m2{1l6h@/IGF`B6s/*PQvd!uqnvbk:F7+yakTw/O/dPjJN}aaLhWVJ/R*5weQH[]P@^I>!=cXF7g*81O@BqxgN&');}elseif($_GET["file"]=="jush.js"){header("Content-Type: text/javascript; charset=utf-8");echo
decompress_string('%hk^CG^ZE.5v]nf>]Jce[)I4
vksP"e$sSk._%<(:+l$J@n;gd9=*1
;0,cpiiV]^
gkO1//h0It!.BFd@7w/^+kWb9?hNMRQMN.bo&iSEM2}2i%?W8rOlkwT]kbsGLOzB_[fz%JgXpu"Fn_,RqnWpi]7HD_pQrbYcTt58Bxr]ylV
hw-(HS/8c=Khzj(BVbN<`Mjk:A_ss<!xZW`;k1L1(Ir9KyQg[Shv.upYdnot3mw7&Wp*3y2xmr
uXH.Q[21RT*5I4L_:jMrTfw~)8)?1FmQ
>&tSJ#!e&.hHzCQXaX7vI#z+<jDTt&@Mgw-knFa%K,y1HBJjAkZ,APu!y?)(H2&7vXsuHL3udHxV3GQ$7(r?o/*KBA&Ph3[*O(-OTxVe~OW-vA9w0GQy2>!B[TS<h%gmAt!k&ho*,uynwwD^OHg,6cx;<"y4ypcFr6iF]Fo6zv#7,6[4yt2S=y6Z"a0qxe@M:EG#U1d=OKQu!yWVeEzkiEB_g*3r!%Hax&0)@Ag]MX_eDV~ravc;~JS%CFcU2n0[AT?3sz%xryChU[zTuyB4gUJe=Z$KKH4lEkpR2B-UNE-CO49L~B)d^AD5Np?J<FBT"h)72ujiGBbvVDf`(I.8Y$^0?PdJAdZ:<SGCwj2ANT{QO>-BJ)AJ;tAEA8OQyXpY?,URlSG)"wPU,9Z-.n9`ZWJ&Ycs0ErUs@e%PZMz7JE2>RM_n9H;W
*kk78v!.OiNOnZa&*$0M0jsi)^]_90/qU]x"c0W:mCx~W^R/:fGfnih(U`OuW"M
yoGI`m#&MJ=="M4O_1u@65=vO
H:[cq"EvT:mJ#qO85UHt(4j@xkR()&]!JB4)LBcc]^q`sp1<)l:H9]2}J/_#Tb&Os%<r6ArH4MZ%1mw/]>qAft,aNl(PeH3vZm3dAdpvkpgYQ5Xi
i!u*~I^WOF0rpkQ?QraMYXf;]ktm!RlyWZ6m|g.=`GR<!44I#:0*>[#<p.O?^U.2.9!4D"#7rD%2GMXmMZuk|Ds>ulilzozTJS0FkV::nMhe.<c&#Lv?#w*)x=<unGgQtJBH9`MH4,c$#8l2a_o5&6<wnfr)`Zap7Z<]3tRnIu7jdp31W,_ZjnJ@7P1L;+DGp1Dux2-wzL[XksnVh];"0n)SajnY!W1hwxcKx4eUplEXSe^Pw?hp:bS&3SOb.6?`5cfmnti&J:+u
VXNET7<DiiG`bKyqcX3-F-fC.?C;LTu1bBD2RC`=Zq#dFYudW{j8bj]
s5w:AmoBeR
$Mct12GrWvs7TC+QNf7^_?9??oMyB@6
:t.0*Qfxbc"t%u&L!AXkBa5LmCRhhe1)VSo@K"rT;5%[sL4+F)wV~ohMdk:/e(f[:iPk,qd<xXTOuZf`JP"fk8sfAe9q^eY7Bn@<BvJ)
M-gEy44zCL>Ji""1/.*I!.k*04<ehJLG-MJ:J5c~^35rXz&Z6R>BIt&Fo24q#B`Eqzsv_<A!,;UT>q!)*f*J4,]}vb/R5=y-D#:9d"PDp(UyGA:qY
EeoV:OTm9L0f=#GvD6bsL_4_xFp;uyRky)^"]MkBU1
92|,&09L/@X*hQ
&4G_UJh2PR^U93az]=aPAEjL3e%B>L2xR!3vv9s5B)EcMe
n.dBAXw!Cm^@B7^]$+Fj=nI9r$ltEYzvWx;Pd)>2bqCLII}jl)G<z
^M.QdMg$6V+=(hKdo4WSn],z$<Nb*k),|E*w]RI[q
2e%vQI%M~V)Mp2`Kb)NMX&c:Zrh8NnXkuY
FdVc;m]r`F(itETcAI
5tP<tNqE,e`4=gVa-Nt</`D<D:!L)uQF#e9w,!wUUyqSHc
`5N$MOntFE4?P^BVR1B(.>#0`"n,+.%Sei`9M++2+WX3)n/zj:Z6bZnE)"[:^i`:hX;69v#d%a0c=ub=W_cC2LV9JP(+*!<D@iv?0!=6bE]gUuN$/"qZjrt0K@=O3X
<B>h~e**/4+%*@)_v`>m%h6if)a4C6|()p+E/VAd5RiCZq@hH$d@3lIt]
O`(O@h3cA3t*84yMEbt,<#/fNp;<?PqUKI%X+=PsRRFccl$21e8VQRPex6s<51cVh]djS4Z5q+/@pn?BwQt5b&KE29JsU?ujjsv1A:ZMKv8
,LdF,O~E15:EZ?hrIHgY(C~FC<%tBdWd%L?
zV8WMA4w<]jrnesY;<Ty9oOJoW0!;B5[MD}UjihK:Hc<8yA)"K{?7)Y5q/
Bc
IGnuZ9%"LUZCvt=C/q{>Obz>=6h:Aoc5Z?`E]2oSUMnIMnK^ye7%1Nwdq)oN}.nx;cd+wA:dD9"IaC-%_n:69S]wY5x=P

OpFYK:5.HA]p(ZC
`t>QZv,m#]MML!6-5%C
Gw,HaOELbTDI+o!7jI81Lnhc.PvY+i#C*PIRMF"N
q8$:bxpi=${%5?6j7ofGv(4H;uKErLFVW`%gBadL
,J?k]"YlPWtJ&=dd
7LjBtiCS;Xi/B<tIyrQ#_-ltry^%R"R;d3@&~<W<!xAltT-Qt*!a75rOf4MaI^wmGx72,o7vaZn8AfpHEB&-T4X/y,_>1tuna9nQ4>V2ic"JhB-t&(m1b9^Z_Ag&8C}>`AKl?W;+*!JJqyP/jNj;)?|cs^9o9eRxc-..g`"p!wbs7-!5+l%20No>VG:0Nu~/Mcwk(C$]a3ZV
MNtJo|Gou["tL^Eu2NJAN~MU9{Gzr8Yp&-`!KtcePReoaAY4TaTUBkE]ww"~W^P,%VkxWZt:H8t/5zu>aRA=UWd9N%fUG^iC]>)pVK#NEDFH/,
9p):hxnA?BcLNNl^g?8>%xFV%nkPhxcu<QZy(U:E&6uT}Z0utM~S~lE/.t![=[@DL657<BC:NR*sB9D8y;?Zoz%FaJU>e)(,U7]]-f+YF(b"1XsxM!q>yKLP{isGH]bz!b:t&G+HOym0-,=>s?si|ZQw/T2(JA5^yl`r%EF3?/P5/R{.a,J+3VELK9>:FBb.9DfJiQ6n?cv3@3|SD%T.1`0?`TA8YkWk#7b[jQ^dcZIU}HG_bGn+Z<Z+H>>/):Ivs:qDIgm&`h!tglPb2*Z
=m]g7_cbEL*Q{[=cv&yPE4oA(K1E.C1
vTYTR9uj+0>$?kdj:v;K=MCt4gz@AbP0y*=o=.mAXL*3-4#/B9&Npm8]vv@oCI3wNfX)p?Q%9dSKIyh!Dz%4%TW5H^r,QINgF;l!.i@"MTNTI$-%_R-+#4
eN/B)Gib;p7VBgg0P[IsfUvt5ZiY4M8&@Kb,4tJG.ssW0XaSX`EpUD;++|4YuD76w7kX&/4u,)+r7;EB&%e[>]1zvN%?VbF30?kt`/I~ISL=)$kzK|6iXa"g,s<N$tb.Z_9T`~58QKh`g#UrG`+-x#>b0ZHX#
Xbs")
GH3[!=CE&V)z.6CB*Fu$AB"eVR.Cds1(i$H,"52`3$k[+<;k+T5|MYu"(EJ0<Pv,p8,x

Tj*^*-j-5S;I
^?lv9
%r^np5bd=x
Ig;%]:cH[d/navs/>O$Z
=F^R.fJUS@:<_I:jLg:?pi>+-Y/6IU_HHa]xK(MrksYJ@Tl0~3Q@$#6B:aw41Ev](D/C,@7yoU0iK=r:^RL@]@IN4lYVhqWvc0xV+s
18*Wf3+u9?_z<.=&/"]Jk{%_TGvD=<-fA6NM^51}5U^K_wiXOO.@]DXfvrbpa;U5*`RS&hXIxl8.<hVu35RqTQY~ea8]YJ5F_"AaS.TN<|pbEwbJQbJ~UAbi):=yrsJd_PepVH`UhB+c*t!uu9$:S]+Z#`QP@J4}cEdoS)gw^|J]mZy
&#ugMN0Ncl1@<UIMjcGcsn:;2{k~-9Fp+|.qD<m
7i0+

`79sSx3ka_?2uFJa6yN:CaE3$7W4^]Sw%ZK-*6AdQ_LFF@cN%!!4m>`LLa3rv5,Cu`Z]jgm8-JUP_EQ=l`dl]f-K4,Yb3^kWWr&[bzUmmf.r:*R$(?631e+A+bP{`fRETw-L]Ss/Qv@.iTQZCTEWMaW~1X^n.
3M`!]&y9f`1
2Cr#_=C:1KYjht.U6zSCv0f@y:^4_Pn(6oYW8m62>FGc-Wcqg%x%H%MM4e/h]j[,Q<&Y(|Iy;=:#(9nrxNd3`rl#TfUA?}4SB]Yp"uD3IHKI04bB-6g.1iQ)K(KFr/NI+K)[@OS>L)v]nl+H7[E/rB)8I?MT4:%8ami<l?Dz)TI`az7{C~J$X
04Bt+.y_%l-hDf
MqE1"JW%?XdmPIV_]KMqe2a%@D1#W3u@Zx0Sch#a3rDCzUOi{c`s&NIqMp8D,]0yK$=/FQEWFW+aKjq7TG5<x#n61RG5]NE<BvJXoWgrklwl"u-GStoj`mb.z$SYTyY;
kRC"Y5uJNS3*@6]Kld,;Mri{x&#[o}g{*a)|F_F~K?F?AvU;LRp,e/bs9/V05u^uhdGRJPDywyMEL"TFgOk9OLyL0OVC;L,p:
j;lNp2]Tuj@fpyhuK64rxf!A.IFe->"*u5G-#ls$1w<^y$Um5h.
>7#l9^1k0)TR<@6JZLMqhzb3FGUMT6wob)M
bP@TICr`T[B*X:]"hHit;e4}8jj)FtjT=tad.{+S4pjzT&ITRHO]
Q:@K_J-eI/$a}%-7/=U9$r)yKM/t_9.;&vw/{0cf]f/$ryl9*S~>[OaW?xkV1Ha@f=4V!Q?SBSq;.-@oIA9-HDH;q`/+NU(Ywd|RvE*l%4KIn;!o4>w%.c{d8#b%O&fk|pHOB-BT?HF[coqL/S@bAsFI7B4dO`QWR:$^ZFDAaq!1AQ#btnNdu)huMqT6T*qKDH>K)I,G{Zqs;CD<Zd@O;;RHQy{rG@vw*ou-iMHs"L#S.Wn3q<|0tc9iCb)%7nUBwf:q)VJS.Q<$g,4*LvAaqK`vs:XB>>uh1ZyDRycHQg[6r;%M(C*<GDL3Q5[UW?uED*5w[^Tf[xsABv<UOH"Due`sRxV5)egpaye4uR8iY*8_[vs(@HZK58AnanbEDy+.a+(o(R@[YXO],d[z"L6?7%Vp3`h%jy"tWR|Lr,gxw.}2HU5cyZ7SZ9dM[R!B3:mwe4{K20[>MeZotMix|n3B5uctP)Ts.HuDwfm<$Vdxxg[;~y~mD+{Bu<A:!w3+k`M93J8o!t?]>+&K8SY:y&#UG_}3ni3VhM0xRg42]n3>r"YnUbM5G
{$[I`CDko=ZSZ
f[-s.ye$EO!+t35csewiM
7N%IA%?5`:T%";aqrj>ZsdD0f
OTakLs/e_=nLvysoJwtv_Kz4WAAXg2Ia+f-I%2Q->>XMWT#0XP%MAXAKiW`+uGh:?etBbW@Lb0ay)*|1@Vv5c7LvH.X8cBH)eF;[RrM43C[
st]^>qq5_ZIvz=-gFp
OH(#2s(oT3/<TUfxb..OaJd&FD
nW
^/mR1)c"_Jw*vg$a*Wt>oU9R]2W8UC@7pO#lZ
I&>H2ASl3*Yu/S0|hU9TE3d>t<QeYvVv6[g0wh^xS1l|vvJop*U1jl-:w-pp^trFpbk<mFxJcICBcR`LprsB;Cc[*m3`5&)X8^0@(!qz?F`[tp]|OG=Pg;9tx|LXRRjH*/]e&xE)uRG1][l7xx?%dZO9`Ko}^s5w+tyL)o;kbXu&0
(irnFhUF,]X@J";VZq0#!$_hbO=%uvL_vWuwte7bR-_D0+&&%vw$]fv)sc/HMv6
xaB0!??4LG<dRy.)B|v.y%r+L7Fp9z5WMXxKB?,jdUk+Lo6]+.j1JU_~qMm(Y&#-Z&)-pXlS=Sf{O__L%SW,
~sZb!+>HcI7(#
g",mxnAah@eE%r,V5>nB-5pqh<
@;Xpm8E]V/W^+p7"g(-CP@^9yf]H>LsttWc^E5>l2
U%pGX@q?UMEdr:y%EcW+rb16`E1a*N<]r(CGBy^m<I)^UXYLu9u*WFov,
9g6=
JwUap;Yr]5GA^(P/^Os-iWO]{f*8N?~uObyH[`Z34eA1>R5ebM%S&ZBPCGOnf`gUJom5jmi=-p0N;a^w!+5(<G-UfFa]gW<Wtg+cFX[84]g[njmMB_jdSBz^Myz7tK,f`F]);uN?Gd;o%GK-vN^@7nyN[2Ud+f7#T,X!P5{Iq4aTp,?AFi:@xgIywA9r1>:h2]J;+D"X[_8L?2Gt<LM&cOx]ZNPB[T1Y):Q)Sb1SGgPnJ^2ZN1j@VAvmLz(+&2oKHVVlO%,u#T:6leq*)j9j>cut=Wx2.bqITpz;Z$c^m.XO(uka#%sK7NQ
i9pIX-527s1wrTn9aEPK|dqHNOKvz3]cB/$*kM:Pe2!Z6u`nYJ,gRuL&aAa@NuxxQl
Poa|Z-t!kfL}w3PQS(oODg5JXD&0[}2a7UY*d_%-&K%I#Y,aAtfn9(_ug+rM,Z5!
g7]OKLS;4faY"`89xC^#{vIXtu9M*?:yr?(wXiavL$.;S_N>6+gopcb%QNdxwHXoq-1@Y3VbD/9eg=UYx_m.$lD)ET+!vVy
P28cDCdxC[L71;<*bMtteTlKRiuhfI|c[;k?7]0k=7~ZN
iUJz$s~XC3DSM)<Og^Tqh>5@*h+lZB
S>56KsRR_D]Xl=EHsuTbhS8vr1X6oA`)1=D99CjIB`l*Wk&]<LJkeaSQrGWVYaUDM:0sy6m,E%p$-{%pW$/7:=e;>#3jjWBXG{.fOmcep(wo`Ww7
Ix
,-+ZncQkbZjA>/@W4KK$gO7fEHe)
Oww,gm!WN*d;};DMan3sUt*$krJe"//[bqYYt_I+2uIa?&mnN7XL0nfkZ>C+<bQ%SvZ)D^1;Fyua&.Z
0<}HvSYuI[YCDYi,gJwg)g"S4C}SBJ:vR6$:zb-hsB]R%vr`n3xn?46
XT@X.a$E`[!qcw~5jTfwvBFClJIKX2aoWn4iqiWEMHB=p`_]
iv;]*w:~sqwo#AbT.h[Dm+0uw=Q7FtKdYEVvRf^O.n
7^c#lZTy[`Q4>Gj_$*4Fes~ewSreBdNR4U-dL+Q<YyVkwO[p@o&.3@MXYqZo>fN*|7gEkRhFSiMSsURk*$^slKf$*fR3~rAT!:q^efpirybY3CFBtJyc.G
k:+![^63/]:"
X@RuH^Mt.9{c~Su.H(hW9=O:w,0gExQRm>d;
,~Tu
5]e`Qh`kygAu!${kL0fO$Xn6C7Y.cT<wm
CDzb{mS65(wI5!Mc%L;-)bFww%_+6[9%GV7@]AEAn[h`ZRO=1mUSOK=eBKUW0g%I7vUFAz!wahK_I[oZP=PJ=aXnsAAjWW;5-JA#)mzsA
b%JJ@hJ_B5U4iAy$w.yguWMTq9S5qnUr)tm<DDJ"2q`8i`5K|84uz^vMcby:!Il#wsxpxc6;`h$btu=7.:9Mn+AKoKh)qP@q8XcBus8^O-5Q2Zc>QQ{vwu#5uF7Au&7jv"%^`ME+Z1`WndI<b!t$r`OpV<Ux:J+"w)/yTS-s+.mGf2skH[G(rG)Rs[xiP1}1^BGiMama5Ts:oUF]e,RjfqoT]BvI-Q<8Y^%oM]gDUlu<KGbM!+%:uK,o{-j`pX.TDYQdeNs20Rkf3:b;
Ffx6Tu
"m")rm9q.$ZBsgkoaIB2GQj)dXy3)&;G]at:)n`j}lF1KqRqb0~U<
!kbE|@+MrcjkwpM!k+{A6_b5gsF3b&x?uEr,68SkLY<#kJQtle?e>yV
WT&yDten}i>q*>t<)!6`AQEej8I:uL[65"2jzfTPG
r9L6aps6N<RaPuxL&UnU*D$tpy{qA
?0x/,7W&GF.-j3oaRSi_L9Fu+TbLW4&@ExFd4MlA`X$8X2^4bdc*bhmKHv1Q~25q5xc3j25!S-y1|PJly`#BTBz$/LoGXm[273apS([;HUCNxkZy-B)lN!HeuEXsol<7Y"9pg`yCJlR
x`H?YvgTlBZXrhU"=5gZITo4S<_q_/P5_I13T*}3Lc.1bGJAkc<L)2O3j=47?hieE$UJ"Z1y,Q(]X)6_B#jpUksqXM/xs^pX(t*y|LWnE@rRXG3cB.e^b^LS-]XH
5Pl}$!m|PB8:)hRklXxQN!RYL43VgZjZ!/iU)xs9=-EtIIP@;?7H`_;:)&G[L|;?QV)bW`s%<`,@*H,^U}n;@^[ZW=$)Zwb"xc3Jvlku]Ok{a8^U
aU@f!$ntx?lv?3-($m>Bky6$j`m
6WM14<kK2047!:X7xWdd3(I<(&m*Dk2z)B)Bbn|Zu.@Qsoe5[e32>LY8VvPAYHwnd.Gg,r*2R
fbt=zdqTiO{3{Y_<O(lYA&BMk
]?CbXV&tv_nj^j#GPJql#2{wJz)6]PJBs6&K:q(r|KU21haMQz);Paml$b;
5#WnoO/:-s;0a?L7oDJYuqj;QV%C>Km3d_]YRkX&v?YT?21E^x]uX1GMjP:hRx"uorkuxIH7-4qZui?vo]U*>2c*GO(`D=T[|PiSOogRd9g3q40N*Toc4e-
&(A8ZwiO_PmPIJ*TT!+f6+/Q:$}Qp0Fn[@2T>4-)8T;CrN]97E8UYo{0BWl4$D256`uI:rs@9
Quzi,jBi>oRD.fW>sLlhdd<fJK}LLxc!6s%bsi~-m_A>8@Jub[jU:nD@!``[/WDbv(lH<=&@k:b,]n|l%
_A:3OEn*PlA745.5V0@^=A:)X(_t2u!UxUS4fw573l}nHRe`c3iHa,KIQ7iIkizX{`ZG~k!>o7R$Vvl_?AWEiVY]ja~b"^f9x"R<#v?KA_.T}Yi>QEA0AE~EiKl,Z>fJc#d2RX"<aoEU~-]9SEiY$i&<vJ@)CS5(+;inh,>`rVPI@QYb/*g4c6i59YFd;992D>h)|Mh&e>KNkm^Cf8!xK
t4Nw<XvyMFEj9o#*UFguz<F6).,_t:*k9ooIp=<QUtWU/LNM|OM5c
+6Ut7-9?LA+[]6%(5<Cq`XvAf`"RQkQ5M&HrxkgaH&~Rc!]t^y@w<E47Cb{k;QiO
E`X_g$3<su;;yT.NsH4L.bA3nu[v]gy_&2R%LZdpUQ/+B7QBMP.PfdP$Oj+uaSQj*<Z*(dT.[=/c.fek060h9l[k5<]_smXqLqZ[&}ots`x"d#UU
,fQv9g^w@XSi3ZGY2>X(M%o(19uPoDNHGF.]|Fpfooena?U]s>FH_rwV?[5hTu:7Ep{/1q5b8k5_YdXl*-$annPGh2{CZfdQNw6Zzgs"_Q9^ZU$8:W&(@gZVZMr-w+B`Mul*/WV:>Nz7H@w:jbeY(V@8JMHq18^=8Sc@dt&cC4wO@(wZns.eXvZAL^|:PJrGVV:4@OpV8_JDk+kK$Ww,ba;UMhhiXS~FzfZ)}R<p*hZ3K2@ktO]YbSJ<q,Z<UVDl+HgfjQ7x?xJ)Amvg1hQtviGwmvm7^mndDW{>*OrRjd)H.f%J6<$3=0%5Pw=N&=HR2IRuw^>UybZ2lZFV">Ti;_z&k^q4Wmhx!v8BIWOm&&
rH%&+r3YMK:l=+qb8xMvsjuh`h?oAyXd`Tg#
84iR5=}fepWUn@3,WK)oyP~a:*KTv=n=u`4VzZh,d6J"$6lh.m$X?%ex:jWFJ<bm0Y9jlGc`gJpz&Y4@(0bY&so]05$>sux,gnAi=[3hFFuRU[8<gMN4
0r`8X6[x?WJWoQEEHwISl7OjLFF:W
mXW]yA.1w1M>[L9@DuM"XITvvK2IxYer^*[{bg-L&xh2(ly:u2ArZ
.oCfZ=9A#2:p+o]<!fkhw5m$sw"Tj/nEl/W,YiBGUSZlL<,[P{p4c6Gs,~d7Diw@R?r]>7*y%5wK4l>UQ4#%ba:.=_qTJ-xW<f&g5oZRaT.M7.kv8(nI9avz:Mf+[3kn5b"W@^#kW%U}QTyfE@"t9n1UZfq
kceDjLTMtj"GD`]fl}lc<n5:_z",1nOm]GxR%-uj5#kQs#;KW8w`"Uu%EfTV9c0:[k>W]
5W$D=#8jvc_.`!ou-GdY<<gJ/F_]4"07vSB=3pJh<[iOa{E+Cn[]lGpjtf#7@g<^@[7,O~!q?/Z&rcH`Pck%+5_ny]]&<<[9Ys
7L~o?osg6Dob%4`e3qDyHb$y.Rt5Tcz
agKXtdF19F)>`cn082O.=m!UY-98D`=s$n2Fb3Z1Q
V-EU0jD`QG3((g@0n(/?2>
5]>W6!I"9}f[^(2_:2_en=1G"0T
GGv,ob?cHW0T]ucGs|MEW%;{3g7A]q0.U^q
)8C"/{4+:f;a!8qGYk`pE)4fgAS
56A9J856<s,HX2^H0XhJ`4H];L)E,@[BuUhLCush&7wipvS&jq0m[}j[75Jn]6n-=Jw@y%Dbgz^?OmdSz),wjvX-lIZL$R;!Dm/o-.RQ)k37-?DrnUc^i]hIr6xVfyrWQ?yB!zw.ZvcqD@fv4b57Zu,ju@(<c{9FklR!`CA>ij:=w#%t8z0[R(P[qXY]uZjDnU2.`}I`Mtl;/nmJ&X<gN:E&rF[TCcvk3bDGnAnqkpRlmTqj8Q(w*mn_l?N0e^n]j]uv]04"E7@kiB)+(>2[D!;G*9_h^xq_AL2urPSMc0)oa+
h8SiOj12j@2e}g*&0PiCB(vJ
yVY9O#6-9{Ol-ant^v/7vlFA3Xszhm5BbSGE0aj$UL_#^>n[
g#$L@s[JqmJV)Q,A%GW)haSGd<-6%?E&}y*]ZBpua3:u%HR_GRUw]&G;4>[qgb!B=lu"vf:]/^bGY25y)<dM@_:s},f.F#2R>mjc4/K(<2`n:"oQP%zqUB:<|*1W#J!^|mxou+Oo
(_S[)WBHLp2af0v?ZsC4jH2t#K-:Q|L5.wYna+1HLM^_pm<2h)!D=N;x0DPl<kTwHC%yxNly_D;h2O;z0O]6<"B]:Q_r0oHp1cwEIVRQG{],<uu;5*M?Dx*]cB,1fUmEBP(KAEXFc{vV@gvCTb322iO]X[2o7XCxSiM^).0_mz^iQl67#QevKC[ER)_2
q(g#{lG5XMGBcE?c-XDb"uY=Lpj#P*!p7M"7pOJK]LK2.ZLaT?&/~SiFLUTOY`~*
gF[R)8UMVX9<Q(SCABN7rTSVb[%ma2O^=A8VM1clBZe6V)8YU%d<!5Hll|6Cvh+BoSQGh&ncQ"T/O&xRVT%A[fG+9$&pjFE;-g^[:2Wqm|:EcgUB={4[>nC4
x"b
EO*lvw{=EbrF1HMW5l%c~Z@58cc];TZf"h@;u`N>DL4pefFwJKX$]gj
F(J1Unqa0E/[
_RZz4VmAwX"{LyO?+LsbJF(<M[8f]-a|`]7Rpd9JtRY/]c.D,tB3]K=)sAFK+;ms#V3<K!LSk($MLu]w^#DdFRPo:~i{%.m^H0=MXonWaOchs(`>]CM6mV!>QXD;SdW/QF2A2+/!0_WCepLyK$F7<Qx2cov$rV]H?kY4OoMJ]A`$^Irjb^W[&Kp
(pgac([<).,D,8wOF!$<TD>D:0y-I2xKj*qmX^6m:p3F3]-Bt.Cp>[wk01F?w1-myGUb,uybo#t.MgEOaH7?-eT&cWQJ_f@*f:`:@<kd3q5yjXcOF{E$Idx[avwxm!
Qy_A@2)vJ^zUdH$XwP_&aoBLHRBg/c9CeqYLv.>_:6e"_B"?`Rc:KM3Nq1QPx[Rt90:
pmK<nk6I#4_Hk>7T($&UIFVPt@djPwtade=b@V;p!:7;@w[J!=bocNR0f1!a`X"hAHz7Visy*q/]"nq3jeaAzo1#uT%
:iw^^bWX6B:eWrjf|VcYC-@mhBJK3_fJms^PTlo]vo78;7026pb0PUZ*q4z@Vm+!306vXDCUy.h>jncfo1SF#X-g*ic([ro<E4tuUj6?(WGjbU_=}(s9M.7!-:69q]|a
3x(
;vA([E#gH}V_FA!5v(om)A^}7]#V.rKy`P-MD}89u(<:/aeyJv<l>T=RYK"mCzxE]
*VC&gLun_Bmy(0b(Wj+TBxJEAFm9:r#0F"?8uI(}wrUYW&stilhfZBR.m8u+A4RmtG<6WX+=w{^P)S<h[YaeXLX1dog"uxh@Il.[BGj-4)+FY+fvZ[WGdPj|q~<)>~k*g?2e3YT>/|A{-.t#!TF46;G{cdeu>*s8tV
R459Dy
Cg:9wFwNtcRIXrrcNRpY$o3.TtSVjT9Zv7(BYI[]d"1gJ4O4JEwkFUNqJ
o?cR(LtYAO#@4q>-+^>{BL2
TMLT6*dns,UhdZejcJ;ncuxJ7J"nXBN-UU&|@49@Z:XRbZ+VX59AP@x)M^[bI#ZG?BKFKE,?qnO@aB,vgnx"s
WnYc(,[G*Q5VH;ncw_>5q<k^x]4sKIi+>uJJJrYTSL^O8(3kZ7V"ZrDrI4nAbQ?Cl|bM7.#beJow`OCcN%&U]M:_K+LwOyW4^es,Qkjhg:k[V#9O&-^^
mW&=EiCrj^(13H*@2<r_+R11uw@?.*{9wxn;(4b57*!G@v]o@`B?.pLLZ"#;/`}m@2FC[rH$N9.NyJgKq"Q*Hu$l3v1yQs#c~,&Muh,skPiBuh1)V3Nize^<QvIkmm.7KU"=pW|
cdC%6i@>{@[rMS/GHuiU>l1]-RfEqhWtNKWyFjgbY<CqAo<v|q2:M9.rxd#y0mW@sD)id=&t"ND#hw0f!z)t$bK[LbqI`mPpJw~]M$
EbXGN^G)MeMjv<
MT[nq1=AWveXScSv{yFq^(Rw:w0$f%gsu2FdK)aBa&c=bBh[Z[Fs{x1m>c>HA41ui3u&dj-umu[H7M=La??U19jnAm.0kE3qo<.i:,a7qmaXS%`.e;vc^iLwr=9xz?/0xWCT{6{w>^=qN[EjCQ#"xJaH;;J6JnWq!,ZFo;Pmx+3w#t`u`3.Ts_oJ>xr(FMJj$AUEmxGPT/LRq#1E7?P15E8>6wMh0EDn:ggvxJPK+JQJVbc8h={"n^x3QccJ",daJr`.[9p7W/Ml*huV1>(>D2mp<Sl/s@yS~&zjr1"LwMzYt(>`3K*gRf5buAJH"M|x#_`7?Ht+lK09<?&`qZrjnG)<GxLqf*s?`YPWz67Y=x
vZFafJ/Y5A/eq&$)[|+<]MUvC;RO=2ta[@hzccL669V$b:yb4PkiGhftH98c/$?Lpg0L`<0x[@ExRiJt"[M5nz<"7:?v4kxdat1{gW4-U8[Wg(!9c2IV;Z)$0<,_M`&x!z67@1Pw/4K
4ckmpnnBA!LEgqH
loo]_ZWKaf2U9r7:b5[HUAwpBf;
nP9kZ=%6O"OkB8WvvB-Lcjeq
xXr^D`|kR/C)gIhkpb>BXl,X*W.$ax(e_E`DmZ(.%C$(KFDu862q:Mtv{&/Ahjtn#l;ZHFlR]Mar|cQ5V4Yv;nedwQks{xQa=FwIYInwQg:]:#BnHe5v=J8YCM:agj3na>22/gBV(cWYGs4i$Ye8N1k6{yImX;h0$2JmhU)e0poW7G$kq7(yFqMtkM^;&+?11udy5LSS$!8Kt@p4lVpUf,PFdXKqL6q=$sc3E`ivGs.l,c$%a$-X!mpnaL)$;df7krX,z%r$_b=.Jio3K:Jr&hR>Qf%G%GijAa1N$AW6O.%2@Gy#enm$3y/5ht2NTt8miK?]0+V,!AsVclw5S!x!$6/CE^-6a?v7-1zfw)Z8VOetrKekJnHjX(zcV=`pU36H{D4U/V.[~T_%
U@D87&CZEJGWyYs[vY<J<!gtK(q1`d`g6BCw1}3o0)JUL~XRnrk"`im?8:_wRVk7/O;:4?9cj*V#EZ,d(1R5EQLvxJ8#`cqJ2M5-u6;K;A;Wnbke<!bac`c-5q
}RVUwptL6M]#+ITDDY.QMbA2KHW$eNwH-%XLQvRFlh&o.T%q^S_cB5^JX%Rn@N2nY+7CCaUgK
LYJB{ENDfE&
j;_MSFePCJA#C+~`hUSQ0dhb9lGhrPqt-qd]MtKIliVFtdWQ>Jn0?FJAJ,9D=ct/Ja95`xIeD*a]$502EyE.7+Uo
-v_slC"
-y(|+4LaHslB-;:@Y`[QD"4@nE9%bd1k5#-v!4.@>>o@`3<,JKQ>oBK!Fp!@X=,m,,5X=.rl,ROivU!<>-L)]pG$m{8Oe{uvjv+"W%?X
DV]W{=)[_(9)8`uv*^#eE)>muQ$
z.&]R/}dhPYx1O^F1)
dv9+aU0my/J=w:6W;2SkodDQ#(_A4J_+b]i66aV3`we(H>_c=fIs:k2brIj@vn*j?0Oj[ZvYlj[~(%NPc2l-v]0vbUe0#q@!-7;JP`ECDtpAb)]<cc_dKK9TH@s$)XMnC/`)e{?2[96k,AD@lPmE_)7165R<oP:hy3cG3c
D<j8$m~Nbv8X#5cVqku5zI>W&`;%!BS3b)3u1!8%4[TY4;NqSX*cH-<HUWIqn].;nr}Jw2&^cVVxsZ-O7IhlG^OGq,8)r)gT%@!ahSCYh$5x"8tKzGuiDcFE?#Rb!(*fjs(Gfb-=FaWbEF-K8u@!wBlu:)
8u6r8~#RG~j<M=k*I&##C:Pb>s(c[I]Sg9ltA(T{j6R?Cr..yZ,P,,q.*ip1aWMdeRv3v=:=tF/5vT6:y{=}$?WWiJ>g>1
s7^L)WEImD)CPR.MR9_^7Yg!?O&:061g:R%KRye8.p^_ZGs
*Dz[foC`yB]o;-ePnq[tgxo"=/Xf{iWa=Fd3iBVGoq|L{4cB?S!6eUq(ap?)PZ72mIX%@&!lGHGr^k[WHto]8"[[Zv~nx>rIdk6V,YA-OVG^tgsc
;4:zAvjxU4D@go^J@ae!ZW1RvXQcE>Hu$?d
;5qM>&(Z?)uN;IA0se%rL)RRSJK>^jMGbvObieV"g`$kVrmo:79@vO317qpE^>r8pK,pBMu2Z}:|:+/KZtSQ*UgWcg5|hL!u2V(]Lvs,efviym5oB:FD"`TMO|^@:0cShU;u_:v7/&&pvkd2tM*1r=O3M1HlvrON(*J^))AG)Ts9hma9mY+>9d_@6Z`=,"<w@lT#3^(}U!U^w9i6Y[R##j95Ig0rA&O8v!IUBBC+3UFbV%$VqxCwN1_1-I-DcC>O5OO?B9hF6$8+xu15#YoW
4nlHkt}TX;Pi8[?Il<MpVHY;+lR"WuV:|87.i*w7p.pptww_-v&IR)gS[HDe-NS5j#2(I5~KTIg5~HFkkO"6/2[sT-VP!(7X3tzq*5>L3.:i(ujFRlwKiI
Z|$UuFW5DP&,SIt3:x
.$hXSQH3#&"VCWi?|*ok5jK8V:lUT-sBEFD%>:o]CD+19>a:zgyog<K$e7]%W8/Bz
c"?[L#`UPj`2pV
[Cqti1GAiaGk"aDE!Isu
[qqhXtGIR2511mBC?+nNs[B%@LrrG*:kFcPkc%o%v(8.V&E*zSrSXSu]X:"Wa?+V9Za!FW6#GObx%nfV+D*(p]d-CWUU@sTSOC`OU=~o@OGD@aH4=oU2=t~Tb(6AO&eT|?ZHLuag|J<K|939.W79-hFE-IpT!$joGG_?[rI$3VxVce*>V:QWR(,DXx6"_Bjkl`-r#ps_+,N(Sfi_e@nx#w($O&}KUEoxX")vo@!id5?)]Rs6Ut}_TPS,kGI5K<kqfU)VnOzi>i3-^#1AC:.cLm)@?Z$n7l^g[m_J!4u``"S/@qGre]8<&
0f,WM0WcP*2-qX@GOl@@<M,F?5OwQ./d%ZuB<O0rbi==EX?$)H(^4/t7C3prlc~g+P.Y~hbmJElJ(BBtiODM&pGj`4Euq#,wkA,IXmTmOIz@n$Cn8EcM1f}:3Y5bXltEd]-MjM3RyNN/Kk>&!>}o;Q|QDOT5j&3"HG#?k*+;]^zll.2k~IZbSW}:4u}pZ?~9`ZTeSfQZ#nmY+M8X*]tn!6(I.h9TbN~KiBOI<5o
5>~-zh2L^O
66`xueDp:Q?8Xk=SE@@kG(p?G_cfLvuoqn5A4s^pr~0}Io^7d-"
xltLj8c%G</5j?>S8pdIvCD
A`Kt0,MAd;)-rK&]GQeVQ;%D:wU(v:/O=;wwhtP}xujDS@!=ZtLA/,WoR^YviF;B5{H2dy?|GmGTez#r0(5`PN:+C.$iiT`vvf,W<dX7jqnHFMKl0cYEiP_q79ad9Mn;[L#vPj4ql)i
4;@Ji&ELsUkgaM>MCc7NV/cTmC$1jlZ<JGjS
ulX<[;wn7Lapl1{Tu"|e)o%Mk*q,MCR8}wK%"-[w94HDaqC-lWe"Us*eGRC]s"w415HpMKa#Q5DhJGhc8qc+J/syV6/1I+Cx<5Hjh)W)eT>
-*GobRh9fbU
yN}b;
=ZlE)#Qi|g[Lo,?$TJIYm@?,SZa*"O*!-NLQ}KEV<FNDM<gpri{K(4D6Qp=n5[{;#OOv&[FS:<Hg1SJ^-Dq.IC(Q]5?%NY`Ki9[*GkpdJ[u#vVsGHZy)DM5lUx[_W(^llCLrAezA=<d8RQe=#L9-KMYh.q0f%x+O%TBn[$O,85g=+VqJMKTsJ_tJG=iUv#?oW5{wyQ6dryNibnb`HZn8]VnT*:H]:_DU67OcW^{g[ouGr2^6nalFMVu09NK2hIV.+(2BcvMCqy5c28<
J%7eHe8imC^B<X*41P
ZvD6I;$~SW?eHfu#U[QHcX+;XyQ$Bv2$y?<{St7+v,NQW?=K9GLOmkX]C`-T9/Z6KNPrJK$-t>)R@O%zE$:x:OCW^&GEAIdyo.>#Le?mLFZE+d%XOff"2d.,L!n*7.!#45<iu3aExk4"RmcY&{N~1[9,FMll)Z^It!!NbFpCHf
]09Hc,qvUX"D,_kq~pShl3bW:gHG&VJm89,"!ZY`^rXWY!k1F=OJS`&QA(Q-B5I0$/#H1/;TY[Ls=.y6]?QS)6kOg]Ku;Qq!5p5J5k!x#L[=&i0)C%tF.n,V",>]5wU[fL6J;_ST/yt:nKP=$-$pNx+nz?|q%Vf
i9SB3j*S~_G>g)M^5f`@`42q(s{KZsfrFcPWRnr1O,fm/>F`}k2[?igw.&eqsR5Xua%!U"nS~wh:LWSm*iW[7.]+YLDz!](UbCpk17xtx@4Pv2C9@l2n_VG?37c&4pFh^b#
.Pm0<a8%<,<h[=6xA<hE`C~uSKAh<;c"Zwi5)(y
Zr3^J*jI-Qp3qPhtCT[1/IGg%rr;UvEu0OW$R2)$r?w&XX)W:(r`%-Op:#7/+;1(GABgY.bj#SN<fZ1YQx!%FqZ!/8cI%Z%8|)JIi5"+.r5"zTg).a2WEfpW!Bd6B&ru&1C_g,D8jYR7Kqb00,H.n&(6nw3-dM+?[4k:#,~C82p!}!}ErRJMK[>o5=N407D"k;IC*OSHAYtiLdjy51JNx$DNR`^/m1jSd-KUjG=/QnAT2o1#%NU1zi);1E6hv7HWsd9]5aa67j5_|NHpU],-np?+YQ
bFSWz!,(Mj1/MyK?xng#/xvlJms)nZMR*jDOI{<<*~rx#=O[IF>MfQO%M5@^htr/:j,cPou_,Eg{C>U$M&*#H+S?wP?PJ1T0q47dVR$f2maKxr-8fgZur$FJdbS01.?|&m]}yMt4I%aXuJ.4+TuKap5?^l.VMkLPlR5=/(k{M!R]c&goW0<l>jWwHX5-Ec7o94dhv:J<mc:{>9pgiu^H5Xl9HRpdw}8}%w3x,Bc?%Hc~l.Yj&P0(1tLhE(9L(08!(N
#y"BK1yB^m;OH<]MmE#[nY"VcGy6Jc_CUCnYwNX(&>VI?>WVU;?u>6f5>NQpA3rOD!IXC<wp_?+HzdPCoCH5.KsUK4{qu,R"rG)p+%nU,k(T`o&L.wRxqot5U`!moW](Nt4,noCcnodIIm(>2EM[6C_J=AgO_ZX-|b5>*
2Js"0tra&+s.;B^GCbGkQG+nujy?z!bAmisdir#]-%!i:Xc7(=>ss%bndD9x2AX+R!c&
pNPMjr+rox&XT}DE;fhXH#Q-@O/ry[J38?WjQT-a0I
*6%)Qk6`7:Or$)%<V/G[FY`M?SOJBT0e0x#`@,*O25Bqd_I4,c2BQq2SV[

ub=9,v1X{q|HE9N>C455-?r8{FduTOGwghUp=jgy7b}-!S4U%aoo$&&X+yr*@M=c2TbfzrYYcy_mEWgAkSU=5:f]a)%EM.;%nu2b5[<9l<?dhEyO<y62VyFoBt7pEbU(Kd"O9lo
Nq{9v01!1RbpLifq)%)HsUNx/mTNtxors"!a!H!D0f*"Zrt+[Q(EonaOV,_yXEco
H#rSdujiB:rJH<[`PEx-;1vUSFxM2`<*Ba3A)#PuJKr~al0Wj6B6ejD|iS(Hmo(XMyUg[(_Wdow@::lqx_dl*2YJ]q%|%SxY
{3XSb5:usaNL"q=g,,#25H@*VMIa([aZ;p6v)weBe%NyO".bj_].z8;*inXf/I}$M]<+J/6QAwVEB6k?]Pr$FIJ&UKh@%7e7Bz&WO?1>?lnr7y$7NLlU*]<j{I)dI6:<U+ZZ9eWN%i:Li+lW"]APA<5&4LXPvp6Xp+
yFO0lg/au=?qP4OGo<S}EP[7Af]BabDUN`-exTZ0Z2_Wl~Y`V4W,tWvfa0.OJ}xP
tSeLzE=Lfk#(43w4+3q4G^{grfsY1_8Zq4h/f?D$*#o(jj#1MlTJ&VdKFL0DIX:s`78Y4"Pi8?Ra|<d#W)-4q:.=,Y/qP+WbG7,XSLYP.XrpNW1i%K7ikYiWgl1_sS7QVRIN;WY"7]yv?%y+HgTQbQ((gvPhuRn.o=E
b]s?2T
o/Pbw3FGOF<qR!w!ETiu3(q8052]d)OysWKF;?Pjc.5TOcu>svbR/N0T4#kR(k8APHJEoa<a!ZMJ^[2s&}Q1@;-"uGyjsF1sG91fwZxQt&2XG%8{vpfQmf#`p;RD1lgFq6a,
[HweD1mO12%HA=qJpk^d>)I;*+mcTeQP;

?$/rv"u"#.:Q
wJ;Dn+rR[Tl-UPXlXq2iqCecBC:ta:28rT#4+G7ldRjn2P$`ceCe@T;-Lg"E^/a+}r>H@g]0zPXIWU?gD(A!//A/"PIC63
^1-7iS_dy;hSN(dn4i!`^>FcdbI0HFw],dejn
YL7jFLJl2/nUt.0B3#oibP7TRGOT9QflVmW94
w[C=>X.40+JklY;d0-0_voA^e|`f5!Re!cA[@MFO;ayQC>B=/qL1S~bu.[d1J~u=SUh@a71whPh&PGTTlv/*c7$7&F$$?YR&MM^g7Z<i@TjX[J0+Hzloa`7I:wB-aIAWfPTOj!!&A0YI/yR4cP2bgG3`0ZQ{iiX/DZ#>h{eW^^-ca*pgls#?llgy#r*Ed~<lQ"7[qtFQ:TFP>N721owmkI]V!-(FsxI/OqX|He"xESiB-#cT>:sXu$RG"u$
Xb@+_[X,Q;r?FL&H>(cVdZJkm8d]oV/jj;"$7;VjO"KUmedg3^:>5VBUZh/99PS`-G7Ui4U
vEJ-Y@&
ppQ[J$ggal%#n7nr
axakB2<Y/^*KF<XRj=m2:J@e,yPg4bZMbGZ,KLwD_u*.h%1$U$4h+ov(KWti$LJi.yeIvP{2y:I$+v];5@}`aHDbS,gXudQ[k8=
w8@QVLI7!P:^7s$9Ko.Xr.vVnoA<O<H8cr+]ur?h@tgQA@upL;>+do
T2cc1}=`DC9Mm,X;5-l)2X1H3.Sx+F(JO68KMbT5]Tr79O+,$j$sICxH2$]bEq,7&e@udA
Y4{yY7fGY#7sAd5:XvJ8a/`
FQ%+mFwLCf.>hj0"WD!3$9[&[-)>Pd^AI]O,^x,lK({M.y~(w4?x
5+[W+.kgFV?
?Kwb1>WEm<ZsoUnD;n5OBM^#Kd.|lOf^^*`m]?em*H
Mt%nL4Rc!ahC;on72fUH
]Xef?hXz<OPyx/LHD&H#-:`uGf4i6<Id.j`lp-y?;x^YDskB63x+v!?n
b`ig^,if3]{s
ZQ7tO#qRF!B$P$=x1T3.A,&-NR%{)H_eD`-.;uK3Zwb/%
+3i)w`k[tp$gQG5*sce$Pw"b_4@xC*Sh`kN`>?plBm%NV]`)L5>6vyp2%dvHKZb)cZW|&iV*>?/.(:BIoCuV5/_.^}:#L8/YHE*O[*chO-Cu^OFt$b6hX+
uXBvt#>kHq";d:P6E_lbaKIEJf<Lv`hQbbwxo?s6u$bC/]*F=e6%{&diT*#R}JO_-f4ckw::LU}5?+6_?AXZPIJF>vb,][aCZ^UN&M),[!-TV7x-U=w=p2.M$&HPDPkC)Bnj9?I;M,ef^4zh@u(e<F1fs-Re@Pv&1y~"=CufwrQ4J.t<F$1gZ%s.d,+5<S#Nd4.S?+IEVgIm$fBEc.OQAH]R#d;+Vf3VGQxLql%>][:-n7EkE#-[/A/R?f1mG*SqL>9CWNbsv3}/aUQd:(mI<cfgW;A37C+]rAnxaUlKL$nhv>i4XeduY7Pj*o>!46?rv]u;Y=tt[oX+@&[_@iWnzZc>@]}xFJ@L?hQTZsWNzC2@4YJph,m"
iV1KDA^,;o*9`;V)^9h^L{)b
jKQ:rh3Kp=lRFUjcq!Ahx!InKY%<W@C[HM9>z8)-)Lv6Xc[7?77kWc.FtC?+Sm5Mk"?MK=6!Eb4/Lrh2_P{fd>{>2I,p=TMG4i;DcewD{m6Y?=gwWf(`85+%Z1at:_Ov0>pesAF,KC_3_`SBn6ca`QaO]$tY@$wLpZ^^BwQce/b!Sn]Q!M._$mKKpN
Z!)0n/89)d+E?2L&&AS0xq#SO5-0]R#G5[!%31VV^Kr05m1[9!6:]>g4j+T2jjb+ZbPN%!xRJBT(WZ:&/W1c/YU}$K4a:>+&Sbe7YPpUMtTDHEEvjnkXT=N]22<U><>F6:KT"LaaXd:f4xl}B&.XP7U9LuoP@/8cB{5PVm!p>$a#/ph),qYtTGqH*eU9V6Zi[cD6[yj8dK^p#{^]M-C}MfA8t.)9WLP^wF^BOISbFUj%<vR5Z&OE;0QWp)G+Orv-n6Sn[hb]c&,AIMMl>~[1(nGy#-Uxe|EM3Uqz[[D~-Zq}5n-rYsjBpa5FJSR!uS)jh2y&)_l>_1bq,-BXY_Vp?$MQ6v;qTmI4Je:"<opK<;1zNXXrjN_C3(s>9Z+zaGX2dx*KKlVFw&31@4`,6pgO9a2|h@AH6g<xO.9qq"C>F:]q^Bi%;P_2F1=n;QR@Pc._tR9XKO[Q,g#:qw9$gft`,Y>JlLkxtaBOD$jmRNl)czrZTpZ$EZ2LU>A~@&)kfN1=<nvJsE"00BNpHvC{pL&<vk_:L3iKb%Fa6x#A/GPWx=iyL|7l[C/](I&yC>nnC{$3Y-PqcK#151NkMOIlK(le+V2eZ5,Jq-EI85h@OVO/Ro%yi,o+)-d
]rhf<Ct#DDL[C}n,dTR+HIVnusW`j$$)9@MW&y2!TKG1CDYn*8D<s|${s
kX+-Qn%3G&$+]k%EleU#^Ko$dM%Fr^d[+_Z$dwsUJK9#4D97=PS[VlDwz)_,*;U8jX,ToM!NSs_f*l`/7EM/9)vlZk8[vf+-Q)C*pnWoP!UE?/C,_ua$#lbl@VRFHvWiXf]`om1-QRa2^!&qPrc
uAK.5$:npoQKHjC+pOgn9c=-:Jigv_"2>,<IJROMtWsLBRW_<@c;L!!e[x7kU<A_9mWB#Uu{/}b_"=1_r8>XS~vKKVG#1~-<^|_(ePMw77v+at!/.08~yYKF3wi}I.D*3]g5f9gU&%%A^jI4>b7Z=HXPqj(U#Gk{m#5uw4AIyVj-BT;HDW@iKBe42%*3r3If!
+5S
RG3p,9-y=~3BOl/zh1d:kLaaEP$Jv)VGOwf9A$^Nhj
o9X3X5V:bN!lAru
u/)M%H%X)XC@.[KphVkVhf6=~(Y=OA:`<yQsbC>mb)/Uyxx!+r^rV
<>e;q
TM6fiTv^>/%YO>A@jDg2^)MfjLHmdumycUbSjgllF)5I)T6C8AK7x1>%~[?F#QacAb=0AeDu%l5UBR/;LCf9eN
J>pUo!.s>B.M.?&7D5;d0<nJ[0g,m!u"pPG=J_yJpR%~ZO<J-_*+(%K)ZWnmCS)nQhS|4$t7,Rq6/=6$
phqdl;Be1YdQ;>;T%#OQ*]uC)_d:tQt+D*>S6_^(uK*(N:cst^z,G":!o-d$:AO_=(bCi+CqP;WYkf>m9K@VXlik~E""2un;k.]RLR?8QIZU
6>1B"~0u?{W1[3,%`l7.*6U{1ZWQ`v*pjLRSU<%8us<$IGE@7O[*9c*c+a70R&RpMh+3%,3nba^#;U":3Fl@mIb/dq:U-</Sig8u2<>Y3ss:%uf[+oCqD.#:07Q_8^T@dhyMG%#EM|WRe*hMtPio4+pT=~,$ZOuU_K&(6/ETIuD2V:>"McLT3a!yDU]9SOA3wV"C"OUy*g"l/ZrWm1&RnKpq=*clszC$yrBrvp/e7c1DYkuc>^3_VGkzR6_(c)Tp_*Z/qxZHf&#!`ybp"mwfI1%,iu^J8gXTEYq%*nnILFi58jv:0_#(1u41B+OSII"zIar8uJC{$@EMWiFo%Y`lTt(603>s2x+6i0iPoS"2v6JauEp#NLGHbm1=E7e>_#wTlU
G)Oeh#y;1D;8[Jj(*0utkCo<nr+19&-9px^-l2h<7O#n,HT+142[@o1:Ow==x0D*w22Z5ksVJNc]D7Sq_39*a38m=mvAkCkM/gqX;s;YeR9x~"QPG7JN1B7YpO@$*8q$n(m4kcC.z3JONNP/0TJ<hS&jfU3tD[xiE;GEhF28*rrj~QE
T:Yl+%TE}PjYfdA1K*Y0yGA`<
Eu;l"XUgyvl?$]qL603RxZ]$4!Kow0)Qk<<]ICa+>>fbm6[9Ljxp&uA917p&)IsBWxQ.vuWkT)9q!F|.h.R:E/3-h;(_4OF$mS%BIsjj]pSf"4I*[$<<~8[ptFv]UM"uoS:KrAdA1XoX6LCNb^d!n/"`y67BcZi^"YTOz])bWo.4eyi"ZAad.@BP3Om1aGQV9J`8U+7HmFX_DZ}B8WkosWwS5Fc94l4`A;ZhNw~.<Tq@Dp~/z^/2*06u?ij8N
sR&?lR/H7#14F48q{crhlg|L(+oH@@b-p//mI.9&L".rYT_.`wFLtP2ee3l;nY8F=ir4b<t$%Z=&(c1$t.x:xq
Ci0:GXp)Hs1g4$1HK9%!a@qH(!Hej^kU3m/ug,4f)%/jiCtvbn"u5Hah_(l:f6dwUMMhfJt_E,lwJ7@}_L+&]{/5+Ym0pp^|&creRFO=/|;{A8<>,
7BowgsLwBOR%Kk
$e
!mFT.DbV<~FtfOVHo=JuH
<#UA=-a[+>dkf`:F]u@`Fnca(*gWuz(|?RXHwF?e,YB20(_`QWG.mu<s
:@RH
(i"VXG66)QF%SYjN&_22/V>#UGN>DJC1<w*HD7I"-c9bO&/#Hh&]-43<*0o;&IVbELBD>z9*O_1<qoj&Iku6+00]"TuP$~8QDZo;o^Z]KueB6ne-0O3&9xjM1K<V)!L;-WW#n-GS?R$zCzO
N!0J-z#=Ot@JiUHlNJH
HWTtB`qB
ED/@&pYn]q
)0Qy=e;e/1h:,WIcSM@fx<@=fu4<N_R*pT@6kg__*Gabt{h`d9H;XUuHh8S(86^|b3:ZtEa69GIA?3b(#Ax(ymD^C@K"V.WFZ/qw;7I*+3&73.H"dp!SG-4yr3oUx{(!QWE>BK9a!Dp
/
nHN)+y_-wpC3[GVA3*Txh>v`E><ePuZ^F>Tv&<6I%Q@LL~14/?cQZ]N@@sTo,5-zW]"rH6O}Yup(FQWjVNTUWB"dDkm.NS&E!vPZV_!c0-Wy`}wYt@xOr3kLe][A^y2b;j*N
@y$`WtZ5~qNH`GuJqhDeZ^AV>U<$/Od[yCvq:4X(uZU,nD@,<3~Hj0n:yy,T{"Un/P43cag52!x#S5F?GML3yugeRD+lC/@/7eC^jV0qB2FjaxY_YHPUt.4fv4Jk2+nl2_25!"O[Y(}Km0ckK?J.)>{^)Kj)ilfJa]E0F@W"BvgPDBXiV(/kaH}CAa#C/G-Bchf;/_|4Y#&08b}.0FiCb=]$W/aQi(Z.VGrZXRv[3?jFrja4w:{HT`+[>#],/Z{-laid3eg^k,nUeGM
2
%vf.nnx%*1oG"wXcmJnesD*iN"WqC/RDflDCPlG5sj$oYI*!}*JF[f>:%$]L%KbLNOY#h/PiH/ak<)Jc-=C>$sc<]cW:wA38pP6#v[277Jf+qk970ekDppEMmhSX#&lZop1xHevm[]tq0p}^]<4@mtb4z,0Y>*O*/+vaPAQf@=skx!y=y4+
pwI,F9<aE<~u7P!Zj=cC
Kj<9q?XPwH419
=j"KV7r}D:&`t|4oeN%77cX
A`mR
*A:a-X5yT-DFNCY7SIXDlV/EWT!e`T6=]]dW|jYeT^uE`bSsAE0RDAy#;O/+Z6<0oDRAtNWr%)]bq"k3mOO,*Q)Jx:cE!#Rp|0dcZQo6b<K;|Hu;Z<Ho
2[p%P{T0;"K#x8e/K,:c;^n)]$BW1@GuNtWJsUx0I]YGd/MCpZ%4e#VG1tOuQ)CqVt5Q@P:M!K
AMdp(>;F3_/BgWIXUgN.sG:6A*:.&aRs)TL?l+k_c;?6<loEt
0_b5_v.:LydG?8n0C1q(:CI:oNtGtPm8t>"x^m/a<@RgT1R5SZKhUa%)^0q6gOXi7m!4IN?^U]c:`#&*1pc[S$daMGw[(gx1),9lwvhv&5R3X):vn!L2`,xA?_8n
"uefx44Ni/cuvXlK.BZqiU>[uC:iUd;H.b.C
r?>l3!y<8%yA}EdD1V?3qZ:$~o!GK%A8k6LgE@tG2H,rj0AX}$Qd_cx3DMv#M.p9em~.WWqdVJ$Wq]h+IL_FjE=/+tXa$o`>AUQoA0)>8@mv.-pphYzB8I/jJK=s{@ARn:r+@:djR*ku>qHdo+ewK=`?Ih7K<kI%?XHRGXr^@)Rth-}!l:mpiC7=lnmavRkB[N!*x*d=Sq#H:1iZQ&7eX[EhZ3KrCQF3WE7h=NC]M^Y7ARzGq%
D$#s:l/0xAoF24v*;DT)L{QmOTRNao6qBaYbCh:`h6wHyE]q*ch}[7,k-5eY%?,?iiZfjf1ykZVbm!x-.$:q0o*U=51+Ab7K8`wT.V[;WoSY_2;*qA2D6z?%<NHPtr0"Y4Q,fz)h=w@@7lOTdg:P[]_majYt3ucm&#h@3WA<!2g%YZwq@<Y$sx11c?;`m*Fho</.11X[?Spq!I2|Nw=TQD+U$6:jEkFtEnd%U`3m7A$&Ik(XlEDJSeQ2/FR!hJj7eIpRJ7Vmv>
?[jk`,U!xhEfMJ?ve<@+sgbhZvm&BM8SvBL]6GtkwAQ0zwKul)"ct$
DwPNOK%eP{CG@-k@Zb)-JM!:*Ia"?yt
bo.)AI+aC7_HH]K}sLBXc>
3oBJb_g@r/,fN9U?4V)G
)Ff!LcorX"INB^Wl?fO*8%*slY-&!_I
QmQW)x<Nt0OtVvAAM;QN_^5dWaT(.)CNhd1-u|ku]ztA,<,QB2IC?m*VPM.3+uhoZsCow7)v!t@$<3TAQn<b(,3zYv0rAzV
#RR3_^5h_l=8hi"p)D"lO%ucVc!]y?;@!e]n8@Q%f]W9/P9yP%jU=!Am&s+D(]MG7F)UbeX&A;o=#%s|`19v^eWk04mz98SfSb.z1Jacvj[$722]KnJd1~)`m}GCb=aUV`0pBY_2nHAF59.1DJCOiSPbd7VL2*1N!v-;^Jrj:s*`%FJ+.Wyi6]QAUJ)YMIV@z(BM;n)dN:N6Ftd)>2:d-^kRA}"jaCn<?u-_[bGT^|-9BvjK9pU?@9G0xAa{@|]?&pu)FIT:3HW
7&I.&`rvp9Tgq9SG/;Lb=#l!:e48hQyS1hd[K.3Zus,8xho9Ni0)q}57E
eP2VOl.IR9E6vbgP0_5M"OpR`UQ)5<^wL!
g:x!i&tAg_Ac%iBA:6Rvh%6>R#jboS%!f.3U]3Qj4(.lQ*kjm&1db=XTCh,q;Qnq"@Y:~Q[_MLb]__~6i#%jfgEJ=$iOiwwqtRc@oKL%eQswJ%/P@T>">(WgzW3sf$ckUbyF)lW!s@#_}`dX/oK4%HNnT_U,$75oXDFBuW__#71<m/YV)ONakd!"AUC,0BMtWPGN"/!m[]q[X0NZ)V{X[u:-Q[k;diTM2M!(pf6:-+hG2P*.U,pyA;;gp>L5iU"A"V%vXL(<Pto1tMISz^>ltL%QGp0n<tkR%`~H:/TQw,)Ik`RUf]@VPCSLh`aUOQ%;[
h1Cc:;?gA8#X;%LqGvqOwu7]T#)C5
XAan4eN4SDi=c!=D=vJ^%l!Ixfw;?R"1cV"DKtE=-Mw_(P5Hr$fK0f!cgvWZf;FCH?cxWnd6h-I342L:LZ$ZpnLU&89Z2dsnY`W)becUKA;:
t2Fi.)CMTHZFg0tD0*1PIe5>wsx1(wH?x:@HSff|-9ycAy3*8xm>5>1g)&EhB.6EFm2DshC(p*[/#QReT:v{oV(z0i;<Ki;Q=F`mKq`My$:0h6Sa^302B`5@_$Bt$xwSLq"#=2W1q3Q=#u2di>Do
[`u3vWRk6<9lbS_H;uu=Y`@SE+rp9k88Bk;[de}mGwJJF%&w10pGx;$4F)ylf*n&(^N/U5Y(?B-9@N7<bfNiusvn=O!>-y[_TQmCi<w&Hk{#j#A9rl@Qw;sKf5+C(e|B&=fh.(Pfa>%1#>wLO[oHFvE%h_k?]3H33fvoo?2]P.CVMoW!G9$ewlbrr;pQ}.vwm9-,Oo%K3XLX`V*gA_mc0?RBTo6d3Em$+oWQ>0bf!u3wa/5g1g/`kNrbjQE:0U92"^RE7T]N_aj_PCVcNm_tpiAi[={?d+r<:mf8}991-XeG#o*xWR~6o(%>T(ju[ld<-Xxh?h|=8Hyar5~M@.0LJQS(_Ti^{Z`*1*XGt?
HOPFV.fuZV9WrF0_)$]xxLa#Yo1(h#"!GePpSN!)yTntX]LH?_1LFFlg"^h7hr2=[9?`O8g+f4q[85o&UGS9qI&lO"BKEZDJ,;]R4b
u@ooI!B,VBlg=mE>BD.@aw6f%.3!M/MW}h.ju
zUWw
TA16V=JG;+$Sl3IFug(A>@N4HQq;ay%y9?V@t6GJQ$OaddAAe
qGINmS.yPNKVgvwE%fD6D#ek`(SYiMYa?l?:jYmXgQk)Mc#WC%,uW,Mh,S_9keWC=y,8"+D[9Hyb=0m.NE]v$CR1xUZp[*bS+XH)&Z;.13]lLSCtGWj
#Dd7.x@[vk
N+n2h/vy6X8XC#c$BBxmc%KiiMl>&M2>ew$#DsAHh
ae)o%2l/},fN3v(wQ9BVZ&s=up~O[4I;,#7w@+P#cBd$3XUHZ7*9FKrr=J:_!oA7,r40bMdGWUj_WWBE`b?NI!C
MC]O_?I;W?B]*v5b3I{Qmw|T+
EwVa;na::$$RZE+!-m4a-C{
n.@2pPnk3.6a>"PYKZ
K,-G-r(-hNlcQR`*qk_Xee1EPD#5o?*3RAjE7E2#)Eq{8DHCwUDhhVQA!Ys;>0XULBK[2bNIL=B:r}@#aPHMu7gw`L/O24j1XX;U1-6!z%Sad|E9M9hy"%0BxKg3Z%G=3RT^9wnm"]6<q~>Z>
NQC)#1JJL!8QqB1sKN>epTQ]BbwTi:8EWf^5<X-WJ}[LF08F@mCiF<7Pg
P4NBE8q<Olsd9jjy<kV!Twho1321%vK$/Px2.*>YCzlON~EG"&iY<z9Hwmr,Q!hv77"S
n`)eF?ZGtRuq#%p?-#0U}W}>6b>Vd>>`:){GYxt7(DlmW,mg&t@&x/ZoM/_bX(H[*op
Da(Zw!nK_G$KA&%
}uHp54sU/omS]X3Z9S9WV@wR#S"rY#15ap1&nd@:Rm^15k*h?D~%Mfn4"Dd!*%tGT2rLfCl!z!b:ig}>Ho|fqG^aJgd=6,8aYfs9i[=_?4%a;FT]wwYfkAn-FH.o#b0
H]>9`kE.6NKo-+>rgR6@;+$kp6./$9PX569J3#L(uZ:P{.8SghXLEInyE`qT4Umb_?VV7_~-Pi<cCC~y$J0g{q/ECgC*-DR]Ri+0l"y9a@WT"`#eS/;"jjCOZg%$|=
*@T|>=+(j"roo->3P,@$-i7eT0[7SeG7V{-+=r?bNL#!Kz6Xa#k/(Ecn/#(jHTgXT!VCZq"q,IJ=t0*,@ky7KrE5H[7cY$4Y;imA9MlxI-U7tC"z6E>$J0Z<p)uzyki0;-`2P%:pi,o1IswcA&.,*
OQmz,djzq+@LZ/i@4O$4YOlV[uTSB9!tIUx6@B
a+p-AXc+{l8e8uQG:eWwuB(rywA`*C>W/?=.$fJB!.UkfI`;R+%YMY=?HGuJ2aq2guaH;c#
,G3m]OQ7bHT;ebcb9w*38t8:JfRpm>m)QE1Lnv5!z%A>oH6M0KinXXLFh?vF!6.[Y)}8}77ah)wX.^h+zIf?ucLl{f/:aktiR5M6j:LHsBY33<!wu`^y8<Dq}f).b5qf$a/Y4AihS(=./3-3+sN?+-c6&7U6S.:K-Li?>8@/BeM1_&+d/QC+VLw+b`,Qj<R@nJpxtx"#KC-77AGGt(1e"7Dr(el)eeVH354`UC9`_B%esmRg;+U`
b0e[82dqFB%!dhCruUA.WqWhOiOSjAD,NX7.J-*@wFO@.cm0[F0Z"l0x]Zka/#][w%YMygQ"7;IOXF*k^=,g@w(D32GsfK`A*KsWdWU=I5<oPVWJWd7,m
![J30_)<cf9v#?1"26lS>y7K[U4AL,fSG7[g?1/S`t]VysAC+UWL?SbaXUa>0*t!*BV5uSL>lcJSk?a7A|`:*7>DIj$B*O(]._gwRq3;m`Tb+DvC6W9;d1T8vs(u*>E/.&ID<1a#K7QfMXw5_f*r_0:6C2rI)N`[N6Y`T#8[F,d}-0)?-~2PEAA@ry+C1OLeas$mqel]?85swz5p.?-U+"D[-C`N@c`,:^mnghi`P]kpvD-Ps>b&Lu]VVx<HqGrv<"kx+x=w?iHd;E;vmwe`u;cRO-^:bCW[MsF=Xa6)EG$LDNu&(FGLnF^[6FKe_&9sKIof;96havUlgv/[.F^(
K+$Z>Go!pok%l`>2<sfGxtiroOx+a9Z8|SM[1C-?PSzmj"?EWp*MH*SAW,u!V.{KR4c$+N!r"Q$+/q0SE*~kdf;8v#8ozk[d!i.EjtbVtv^<CPuXK,Gv|t2rto8.|/D]p@Y3/%*DL!<kDZ$Yh2ryfbzK(awDHELKg[h
dW7s<b4tk]w_JJDM32&M
5"H-ul0%dJ;o%#:FW,"f,Axnm&#7!TgKQ]49qz]-h,DawzPf,@O7]GAC,oSgbxDeIF*P0~#|ni1aWywMw%?(BsCdTj&8e7_;?ARkacI7(qV9)(YhhKMR?O>V1cFMcZaFw:!Cgr3ZDadE[?(PGqG@>vK{0<jgr*VZJ}[$M|ao9F+75Z7j*=sna<j-XA.N1ZKO:+lXg_RMQo`c
+0e1@w%gG;iv?eIgci}0UrU*?C$G5UBUwi?1J*b;{4WN9MKDXVg>i9R0b</i$Vm1e;|SnntI$Fg!ZprT}>+t@f`K6YJB",$[RpNC(9[2#D1XRQ.0X9T;EJLc{;Ufi=rM~)pOMNr7Ui}LwP[</aR8O[pKX7~9rkNsLdnsSy!RXrfRH=Eb#GEV4IqiCrM-HYY5JlHf=KN*](WDnEUftBxo]u@X.,f&8M!"sGzBa,@sL5In3KGM]N|D<+UH-NL`zg>:o6./h&bFT
>+HD>o@PWwQsBx)gho2W)cXd[)1r}9Ex|-JZRgsiO9`.,e/<]K!o
pP/lq<X.[oO~E)d-^Wu/JNf-0R^6&DqDR7T^J<]$8EW($&i+*IqCObBx%3cCPOLlfZ?h*cHN=%w8@a0Uf{mF_^YmuEsgK]:`+Vb)=60Kyv%D88G:uhlecxJ~o!0JO+16c;lUWR]uw[Vt#r0ED?2tIyKr#w`+10/(6o)^,%cvlli]ae%q8{Ou3WS-;4VHjGgCXDCYfYq~!?gDVg)I_#8%HOVy_H+ov&^13{$.pO&ctU2eaj;aGl!Ina/w"
%m_~bs+^egVE3FkeN_[y5!){^I6`GnPID8o+p2L(uV>tNC+n,JULu%tO!g1cNJZ"0Nm1"FMg<5(@Fr_l"WI_hi@+J2@Q<snhvhrCn
$ug&
wR[wF"`R,Pxp},.$uHy_<C6gXMESJ55Jr.9?B7
1p!2@>WDN}0)2)0zs/"5s*i~qgbwvSjHYvCddM]=Y[eA2gc5pgn@-cR?V^JuW}c9CH/,xs!{W<;0cOm3&r1"#nU*/=wEtTI.l~OL6Pz)6*vM3&KpaLS`U3=;90w[002+cY&HZK.)bj49cY0o/uRPd.53YPP%91kR@m[FlzwB^,B!Cq4s;0X"B!.b/e9?$o
(mB(+40>6*L7VT^Ik4C4Ia~qv;4iQ
$E6v}65l|FHU"N7XCQfPk@)[)[_KI+c7S+OBpT"V$8oh*LkNRd&+=_]o`KeFQMM:U]h=dcf2`TwYLYQ$eM.9x8BujH`aX&BQj+Ps"f{,s5f^LijYnkbBcKZU:^0V#NRf}ueVc*s:m<<q}j!VM]1!ndrG!r&w7XTq&PwQ}[P#I"U*Kv`F!E|:[X,;B*2"S2@VfWgG7sV1}XtRY2u:K<t*M$k
w+xxh50d
E
s[:S;@jYR-^`+)a12LR+Yk$egV5=Elli)8Ioq(g-s!Zdlzd{OH+}bYT"o%JJ!w$A-SIEK[dm>]i>a^2PP/Jn"&ctK5TmA[)Pt!:c>y3A6N+S@9NF+nv_*MLR[XS$j_NKVhV5S
4;KT/Q.hV+[<EdE"Wg!|t}2eCsYQ9kDxmb_bJ?p_dC1%Z2caBk$Q`;l
Wa?*VK)]MJb4^;lrxqp6/.-D;}XK+,0BQX(js8
H3$9Qjz*R(<6>
%`7>gJRb_!crnC0K2$3kdIN/3*o<&tlP]9LTd"8(M_23jIrCW
QWzyt[qI=:tRw(@n@I$,KTn0`E}fX5"BNf00b&!Je:a#2W*2;c^#eX
S.vT#@,Z(DDod
DR;RU&eeQ-%:+??mS4Vo(VV<&Ts=Yf1G#"/6GP5S/F+6K<_)u"s;`3SCKzt,rs"`_Vq>2mubk93&Z`Qt/;A/4&iy@tX{qgDPG<<b(;bV;ZSS.Shdij_TCo<Ivc``Nmmd;/VaW>[cex/w9]bg3=gvtC(l
OQ.U3b;j"Ft2OF=vy_BcYKb+G(j>OIfb!Als<cI9R1D4-6rOhC*?|,C:A1eM+hqBT].ZmcjtmU)K1kg1E(<kx-<rERx],fuX,^w4NJeu`R%dEEJRJ=[;@ns[)0t0A,Od>SAmx#k,<Um[{[:/&[#X0pUM4cyv90KH%cF1w#0Y^6taLk+<HB+^x=xv-
@Qyixr`YJ#KNsZs#+7hj-DWiZ:"2ZCnBzrP>`Z87kM7]pX?>kXAaG;:/b7,n9^2tOnsn9hr$wx18t;hLrtUFcx9w*bKcl48K{L2sh>}bBup6][scmv>iKjevyIID_xc
K)"EML~4GGfyaZ+8@>J;Gy?dnxTn0`+glHUjSpfr%w0_KvZ
UJ}>-$A`o83W8cWp7X^`?1hTt+C$J]s#
M<P]O`>}:9lci"(s(rC~1Qw-t"hziM&yTgq/tQux4;oI:ayD3lcL"U4UW>2%:dm&qfK,s7X.Q0xWy:Wf`Hv(YfxSUxskvr&C,>/A;h=z*7=B48Ehy{68Xsupberu:eHBU7<a_g8_&fHB,l+73vdg=$p;uLpC*_<{xM[u<[F(!+7pA3u1N.M(q[lZE[r~dd<}BhSobb<ZT,1h?o#:qZ9a;ngwhNBiwXaEUTB,)@rPt5hko_C
1O#R6^WSNQb*A:eeDdwHgVmVLOXfB!H4d)kHJ|1-%?.MDq?"j^+qe8
)Oj
&,{k`^
^OmrK&Uxg[u-6]SfBh!m_!!__r3`(P%%IdwL"~JjU%MJqH<8Q>:<8BA;eoTYdEd8V`U6I2tm:[&c
A`{tfwPV!H.S[e>:bj/[d?,Q4@wkPr_LNG.a`?TxbAO73oQ5P;jk2L4
h]}fh(}C;svD7;-ZN,*6Nyt2&l)"
$a1iPW`z_Q>#?7i[`8ioK6Nc.{vUFE:FqScmx"9qx:br26R1`"J5Hr2?$FHW>,<~>B:G@f.}^7llkTm(Eji+u:Y[SCMog_gPYYctm)RBg=t4TkU_]XqmOUS=AI
DDWQ~m~D|/`dk0NT6I=0!gQYxc$aaR{oz6mT9&34M8Ld{gbA>
*dB
_b
=:
WEgt!m0[l*xSc10d^.+yvD_vIG="gn`^7C5bKg]
bDp`QHLAODQy]cDHd.^IMc%bf>7cVtJ=VKy[cOJB:FQ6F/
m5km+?Oa5M5ZYBc;BJXIVT8K&xyHQ
fT+u$C]=[Pf|[t!,?*
=GKSUmN8zkq0|Ie]"GfoKDK<k&R=gYv]s!KY3@P=-C@pm->s(/g_frv99R<85=%eoY)vX:xleh}-@DQy;L^Get;-1u1ya34/DJK:y<2Lm=_U[If-QH9^Set
U3KgoqH;>S:8xQb
wY/Up/{YD
:,Kc
=boc&@9at&rpJzW4Bw1nk_Ldp^>(Ql:m=f-g?<A+[+V(:/bVq^G>;>;eSHbwE|IhkTOg^B7kjP!3qz`
s%C}!t&=m|Aii
iR%0
2Q^A:n$h%l]WZM]30RP@q
_@YN`g=wy`Mk5E*^e.0xVhgl#!$f*rXtAw463jF@4.xF}H-MYh,s[]1WZ4q0.7|5[m3+>,}v1I.LHUX<amR+AsQw4$?4"N9J2tYf,w~@URx2NsID!cH)"6X2qrxS@a>EOucE+"a+^x|KW/ey<F&EJp~uYAk`iy*i]n2ai4T1:t3-5_/+umTT0Gk0@RE=nQt8
sIjMJv5-j:JV;H_ZpRy&6e,NOYz"H
2.3R_ESpv*>q_A()4[N3J7+cA@9gEa$@=|!!TN81v.mVDxgzfxO@ZKa~e
d5EW?`<plGhhIu9e:"g,^9M"J7#{

P:aL>1/]vU>.0rc)E1c*oZ(_J|r#*ta95Hb,$bWn=_m#,>xX0"IQ%PH/Vj+k<V&[TigH@qmCX-r8q"k*`ic)nMqVb=N|o>
+Pe[G5^VfBno49Hrtgz(HM](QEI]Rv%:OC1gcv&`=fZv~v>OdfG02cA_%yFae,2mMHf(,qLRC"]i]YeZ-$U*3_GAUBBa*k|H:;CM?Qljw994s2EImZ]`R<9X34OHbLznNg~kY[^f.^)i*G,R(q;]w/=,Vn55`w}sX<3rKs#wt3+k:D<m"lj*)9cWwwyEz=ZLd;IAcyT.<rjW{E.kJ:AMYcx*J?XH:W_V:P8Y,XrbPcV@~y<jAhpMQL5uIiP-7V`6x[hY>5>kuoWM@g(]+GaKryV+P`*c$1Nc_+Aqy48kPvn6L>E<O,~j7rhltd/v9ydYGGW$VY5JCufKWbtVvKLLxQvy:[Ei0s#I@$5N2gU=!HKmRqF;nukW$TLF$ra
?F&xI-F`rsw3yM^q>NH-{o2[nq?rNy9`wosmO`p)$*yt`>NpjfrB_)cm*GQNn?sHwtqJ
-y-8`~H}-KE#R()w_)YGQ|i]%o+3U@`,3IP#_uPV/:l0O|KZfvF~1aE2@~q>r7fXdhguv"3/^lJw,)NEB}_353oUiEq[)yP<ku/iQCrVw;YBQ?hKGV!p2^mccho0Rj<3bJqr!BT[!WL_1clH`{;+4!Jm)RK;kaCz">JIqJG7Y)1Dev(%kMN;6xg]J>$URw>vRU%u-nlS?Z$O::`xk-&0VA)
qDHW%fW-Sv.s+*:v?!$d11QPRCM
Gu>vV{Jd!{@O3>&U&t;/Gy-WSXp@4/T,y#!>YZ!b=#BJ<1DVI6It&I$NWYvQEGqPa>-hd28x6w6@ZW,9L{#9L?ZNreDX`el~rx%FNY
+]ljNka&c=*h]mLb=:PX#Z-x3<CJqnXjwn/XqIwvTB9P<v&Vq_SvQyt@K^~wThw05(BCtuicd,SIO)<Rwc0;2+^Z*xg2"m.$/VFSkdW0(Gc3AF):fx~X~FAqME=mKM@uYT)7m_%]_;)4@Rc5n]_d.BRYg+u1oyM0%DG2NZ:bcoH[I>rEXI
=
E0>fa2=q6$I
-pb|Wgj0)?<AwQ(Uy{.KZmu}DQeP[>)LgDqFuXa,
&
Jhlh*REQp*fNnC@
CE}=7x}/v]J#l@QZ!%.A0X$L=7#@vS}_Lv}Y8J;S:@&g6owfOCc[LVY$L/EDhKdob^0`5NW%%NZ*B4D+%U%<<e)4hv}a.qS$DWvFZkphW<$0=/o?SOJIk<8!gUR&A;.s[.m4Muda5pEVifCx-lS$
372td@DJP~MOk5Ayfq1j=/McJ[VQl?1ztjK6d>VeAt*Ux;c`6uM{3OWxm$0T8ROW@/O^DH?HM1$rl(.|N:=l`H@TWj^Vi=$HXIC;
K=zr$P|nC3K
Nd_z$Z^F<XaP7=-nf2@jCbt@/-fq/k?=RO5<GjEkA&or(XDYmYycP2hasCEZ@eI_RjSdPN=tRVv*qQ]X5%6"UVBx|LXmbDd,m=Jndx~<6r=[sju6@m*`}9$AhXLDyu3/P@nPFnhA%aAHOJ?[UMkK_b{Pr<-F$kkdA!jkm"f4M[{e^=Z[5-gnw58(}qdo(==pJRvOo%BS)aSU:7e0V(IS9u9MhTF3f.gs-vD
)Q{#VK)g}BTM2F8Q|ss%=&:i6*Im,Bcq`%UNzT8Id`QcjfP4YhtnP/_._)0H^W;&+L`r(8*6#&,YHShD1cpWQ?FF2$RQTl@EGCNE;(zg<N[7[3+"|geHh&XyIE-hq.dJFBnCfHI?a"4mk3VXii7ZpI0"&^iv6x%WP":=SNS%kfr*:;D"J/<V9HR/S>ZF2"odMUZEhPip:Bjoq-6[>Mt`Z/Kt:?5"omI8KU,U<YbE++:2YC@Pq#,],Wy+|Bw(4K8+TD"cyJb<6_/6k&N(#mCFXwg%_G|9L,yUpFi:6r|+.U)ZLrP,]R>d[7`-g(3^M//-_RRES
*Q[7A<F+]-O.@%;%smJWOYY2Ku5SE
bp[]9D$JO011]"0SWS>`z`]Fz&cF"6{RxF}pFTM0eVEvsAo]D*.fH03nNkcmshey=XTjU/vh4v`@c#4P8i;H$eX<,88FY
b@wRo)@BCov;?27%}T&p=ECn|
Rj)azgRpT/v]V66"()OZ(?#w3oN]j^j#I5pi3Tnx^Qn0G&t<xND/8D=B)uo.E3NaJT7B]a&-L3x"y#5szmKv4M=f0NEyh<Sf|;}_)A3kxH*r*`seFxm?jf>#%@.h}&4WZF?S6WynQkaE_/
5z&BbH5*1zWVyXUkT]8`&99d_<MH
H=l%]VoMPk3Cbu{.v%I"ONNZ?_+<^dV!uW<:/QX7JHW!rid+-?m&g(pidr7SulA`LnHfav*Uv/*_2_I!s/?odpdyRSd?B4y+*n`B1x0IE,Y/@Crf>8VZb!Q(J`6;$R,y:R
g#Z7"$WdWD!RwHWL"dl00R/!WYU!8kC@aMpUPUJ/#k&N]?L-j"E0*Lj.BLX?Pt05B{3fy#NFcda~_6Jusx2n3psOcn*ExSOG+-f&q^Y@t|Hf#"Ra>sg4V$(@$dQZKTsYj?*jH,g{$wpZe*3W+r4!t}oE#HI[,"aO<B[iB(g.q*CkPRn_,K&IF+XVY|:Fp/frm0by<PrFe
</qBll&yfAG?lBng@xw9D9qK*^pl*2mNX,59.`/Uhfm8ZHGen}B6k*kcqL9|1Xy7R]iuGvlmsZL3[O%{K)jPkSd+x~s
eI%n:"#rbh(sWQCF4$Se
)8M+@G"_PCLPCHM<cxOv>nz?DV7mQjiX
?rM&>WT|Rpg~Igx+
+H.F(N%S2-"H=rDDqu/bE^)CFJx!E^mMc>{E4i{v32rYtk/JKns_sMtja/Td"h]j}vyL1JR?#Q7yuchy1`dyh`E)<Pa]
)Ookl:fNH&q8r14qYF
u#-BPiDZo@Y0;xM]MyKFTa|<[uunsk9NbcR@.+9ky=8
J][2~s3%vs*W(cmsiLO
0H@LE;R.@M?O@Y"Z2QI()MT=.Kt*RprO7cUS93@P5hAdo(x.6X7o&j)BjA()5w(F_)2b^eur%mq6/M>]ekjurl)@sGw(MER
j[P**N#O[U`7P
VC4.5JP<[NN4C><nzNLQr4Ydee9p+
jrUWuG+/S+9P.46z)Yq"Au5j/L%,!![s!^kMd?jo#n#pIe::Hq96N/LaB8[;j%=nN,q7}w%dX:vOC3q/hTT"w31qgcwK5:ih/TYl_o^RvDnxtwVKBs<%Ppz1vPn=DrojK3hvN(;a|3VLpd$p)*/4zqpOWt-J"2%dE!W0Hc(xs_kUde_owRmM:Xks?hPON"4K#ej"}:G"qsn3ved9G(.:Cvp,|8*i]-r5ys2:7TYK{a`!yL#![H2B>pepfxGaUjpXr.$olmCROF
pM`{9y613.A[@CU9)N=|vS8R)4RF8IhIKa[N%sU4q9c5Cu"AL&Vhv(m[#60mt7j-bh
-Yf(7^s1@!&I77h$
z&[7Lw"CZWAx<oje08@A(4?Ose,G,c&eO7]XO]M,u;=$X<5n1/6vCpjs,^?gc9p4&&^wp_>_?kZ^"=g4)kZ>LzGuwCDH1h]|8nT"k(5t9kn}9&NF?i)Rw&9l).%=&FUmaI8jlPy=C@`(CV=9Cw$iD8CxgLM)>I0ABTO}`f05aI<e3T15&?gY++6[Wz(Z$T$J-b3uDP1<*frBk*^/0i]d2SQz:x2*R?.NlWI$brM3;T!mXq;lVybc>T@`!%]ApJ1,LD2CN4NPk32U6d#c5F0x!1w"j8]=HVlo0Dp~%)6<:5I$1U4/#XEccd[z#@w?uIodw;x|adZ3:{`+R!T1?P0XdJ3~YzfR)~$.37!HaGNYS9,O]@WKudQ"_f&D$OyN-^JR?ibbZI&F"aP-3IMT*xASLru)Y+x_CqIRPZ$RCPE^u%9_Qj:Oer2I+o3EMi_)ahDNOq<k_Y,UviFn9YIA5l,&K
O(35&6Y#nRL}I2dW-g21"wr4(n5p.h6cSGKrwrX=")G2;V#,l*k1ua(lrlnR>#pRQLGxFE*5OuTR+a1s2G`]xlx(]kr-;y=iH"m>Nh$*.KlYPT&!UPg5i|x%20It?66$"k]BT5w;;z>]O/l(5YR`4
b|I~$j8g
C-N#h]IfEkv3e3
l+gaWEhG7b2okSZSO[!,<?PpUjh9K}mV37f(h|uvmiG<B
3Jy~).:/^OXC(O81(y((wy7YeccaA
)},qyjV!Zz$/fN>cCk,r#
f/K.g"yd9%r^:WM[:6Y6&=5h
-!bHP3AS4%J2}i]vwvb9slNJ@`5PFDtI,Nx&:q8p|6r.<#<#W<Dc(<Hx";W7zE<PFj+m-(7:];{!*&>q4pm!ME2LdHY90N)[]a2)Jtp)aar
L4Q3V)Wd[]YVIN<6,wPn{Z)w/<Gn@G<->PUC
*Qu@J+.%,wp47GSBgTX[9+95Q(xp$G@aoy,2f"#OwY3H1BnG]O.T.CX-Zq8B*|</qk4NmC;h-<+RC`;hoM7}u>.1Ar/_lC+u9h)RS{$4g]*WHWkEyR(5uBTsC/o-9,6M-Vy:&:Y5v{AcLo[v,6KQN2XVS#"r<0&AO>bt+0"X6i8-aSNVA#QW
rY2e!/es)^y&GHdAuc6[2R[a`8dVWj;VIK&+"Z(QIb%!so3h+^eGDOD&V+3bcqj<9FrB)kkFqQ_2{G?$=NnT9_&
~Bi)`)hTyt|+eA)VUUc/4+TLsh9*J:ZnN9Z.wes(.S++HTO*K9e8`k:MQg8ZCN
UL:.0e1%Mq+F>a.L&c@6UaTJC[R9njg-xH">X9jfwoq+gDc,=0kSIdp&YZrh<0M1?NOH4j#pWRFAB3V,2h773a@&K<>:g=1)/Sd@`4b)EuA)$0wPh{2Be<nR.,Z[Lk8F5&VW_qdJlV<9[@F~S2f6RdV@@DF"bNY"HUXM8PJ}U1I-AA8vW-Q^H]92NcT+m2q7DI%a00JyQk/6N4+Mw)Z_SV(zoU@>h7[E"H2<Z3YEe68dr]R!%E%|Z*H20m38B29
"ZoUDsOA(.?:_yQv-Z#`Vm_=&Gb)Hnq/*IQh!h"*>1t8"Yt,;NlSS^K~gVCG$7YZiZJ,;9A5`@7#<]dIFR/;^h9/l{ix>x<d=t^v<(WpIxDYp}59^3rOhcb=]OG6g#V8_;9)LydZetF!.?Q`ev
(Jq6wLWlICPFVlB&bg&mti~>6KF;h"n?Esr,v4zUV&/$uPSX`jUFlp)RZZearD074/+L679G;To/tlA!^<2g{!RrOb
D$EFE)7ylnYCPi5J?cOX_cGrtm[]hT/4!DeCj
jG5&g&B=ph,,,E-3ed$*6%HilC%P(|n8e!O!*2L
gk6v!U#`L&Y"*ESzm%uh1D$zEQS:Ni<<-vFZvoZ4A;h}6E([j
Hd7YWAZ[[URE`o9*[y.H&BJrf,mhwfjC;2bDbF):3.V3(s"uNK%*IBgqqc?[ICHh*rLx0(sZX"Pb47Vc+#L+tx6}7OS3o85IL0G9vIc5MK
:q]9)BV0O,_(S?p8HJhLE4OoR"XUwe1w~!4.[">,QRWv@KV6y9A[hiS8$hfC:"%w9="z!sn;XyT8v!)V!$0`.E36p[CID>bVI_@c34l%Ua-%48%xuh1
,D93_21;k<E"~q8Tk%Ms[UgMgIVA%0-!t$Ue(3H4^%,>K#x.qO"k)P1W+Qbj}e|f4!3=5kx<;^ptZ.nQA.lr3CMj~obCHxpaY&m-dlX,b1`wsX|2L,IbQ6fhi>UqCi"eR`+Y}MoI,M<.*2pyf
3J6/6(C#
cO(D1Y@T(4moHOuTA+:RK9*#?ZqG!IVmTC?h-;]E*B)6tR
XpFfD+fEnCjG3o1&}s>
c#L@sG.2TCI$i9[A~QySI<&qtH+?:cfH&1yZh>YX+:M=doTS3U;fZ>$4i,7AcLSopOq6W`(3F,c"M##HFNzSAY8tpKr%m+d
kiIO7F,=THe+P3q8Xxmq!]3WUmHoC>(5f"FPv=m
t
VV{O)DO/Y-?*?VBjv3y.8@BwoO5?1Ui9gW#Q@2[Ebl]GUe"2pxo8hU37Xvln%?_qZ_|r~cZr_8"1g:b:
vXoyecc{B{hNqcEo2{DCJoDr95E"hDZRgbBiI}YNW~5t_u!}VGT"dZPdiyas4},<N_m6?k@9x1+q/#LW^qJ#Z<Ir9cf(*K5&KqSUW;R;Qxk1996nP|xf]/+}Mz%#L.VTehwr;{W4^p@^GvHbE/A%@AjX7EDu%,1SNSU60t<B7HxV@<WD7Q7QFBAuGORYva_2#QnIwzUVJgi}M&j&9x>YpIt{qDP+vU&n9$OmJh=P>uy>VpCg]yt>fKE@,~rchvcWp{t|4,-rxfQ8iQ,1q2KTMM
nocA(OJ([2K?ou,O~$=$[_l_Ioi=Z;bipQZTFZXUj7N9KyPTn[41@)9vvxn`UMf?n95Z|^]FZ:3aL?}*{L{>{2xlwJ^[46L?|@e6a@P8wwOr;O2%0^,Z_S?ko2z5+^JdPsG/WU3X&D$,|k
JuLW[:M,d=Dh]70O*%cl<XB6OlQD(sqUm@H<
T
%6!O=.PrX<)u?tffVI~XawCP["$lE^rE_L-6T:>2i(`%&s.$05Chr1
1zKSQf7?@m[GeL<W76K7,yeUq@3Ox"12R$V-Sj5E3#<A@D
Q_y<&;^tq*O
jPWi{y4"7n:9>-u5eEVY)qaR?2n>tB?Ke,[+o9h^rbJlP?SdYHD
%%&%7]p5lGV_cq,Im^MWj$l;:%ipTvZ$:T75<UoAI&=q:__3F<.V/9s>ZUMN(j<]b4#jFGJ;&!7<(0~][*:k0UxeI+:k5/C<;R9
9k]tkY=F}:KH:cJb@fjQfPx[/uoee=v,l9;<nN!T(p`GUopC~R0,qxFKZlW^+V@#Hsf8`QK3^lsFxYi#?A+ahz%
>,eNmT:s[y31J@THU6no6AMi6
mg{
LgcTn71^o_b"!.c>jYO32,UR$"~;D*VKK-UqMGg<Va%:EWYS
o
+`!n+d)~E.q
T9hv#IF$.@0"84h4l,#{&nNn?UZu.7g#kZU*MPrk<bL}wy$wO[f<y$0.a"E%*r2f#lo1(V]2Tx=a--2bE="[wQHC]odoa.Y]=l#wyg9.kMu#&>!</t>Z0TFpwANvA
D~q")YsXRJ-!CnT^`TZQ<a!u`FLRP:I8X6*]4%?Rv@oq]TbS(]!yA73_nH=YL}!^@DF@#-YRb-e?PEdR)NnXaYfM@VA0e{&tdMa=#]cp"b+v*sxEC~?q_ajGR{iuO=&`I(fdt]=uTaHY:`G*@]aT/?NM@}*<oky_k>%`j`x(Rl[y,"H(L"UPC,Oy&]YX6@xNP!x"lm*6@uI[&u_*2~B^IX6hX$4{R}fSQov:U=IYoyv(brI:bd85BRDS<</d).PE3a?6)
PH!?YOk*xelCH{`N!(-1__>`/jQN56k>yVGwWaryiyX|!./$UXo|_`K8pxG{x%hV9L=7H,^z4+C-nTO"N6="i"B1*gR=c@Pzig^-eIoOJ_owHmu~<e`(xxrCvKOwaM+$R$,<80I1CH@"rN^_7n-vnPFq*XbIB@I(RPa
e$
4Z]J?yk=%aixnO5%k]nsP1s*kGM5inm(ery<GRR2sROf+ep^ygV;VD)^"XfhoUOq[I$WJEmK3KB>T:3(Yxb%#haF!ici~fYq,F}mQtKP|CwKglc[E2m4|9av+YJB.bT5?b@q/3Hbq]=+j%94@8|PRc5H`,c3xr:pDUaoFI`6l"bFj<*7?GYIybh*alu,UNS"%b.rnAHs}JIg[lc+_9S(vj@$/0?%`B4=C<eETj5"0ROxnc&ki"ZjL.ucQDPx^Fk!-[3L?]zIKf:_YhYiFOuF_3.kwDsoOI/6}iPLm<ufR="+qXBG`dQVGmy
QIyy%pX.8dk=+J%MY"Aa;]|#Q<5us_wIz,_,gUbL7F8A8-LK60^C[D$(dpDarIkQskts7M9Ac:aN+E`O@qD
J0UKsq|CE6YS)5c+@%W<WM{P)7NM<#q:^F1BnKuu?j=)Xmm?Nd;XD_%H8,0V{7cn,:-SYhy^zs-4E
rYNQ95ip_*>uwpT&.]aSN[TZ2gIWMGOctMNFP2pC@ai;bw2Za_A!TtRL?^,^dg"fX,>)?,h;u-Rd2vW2nOt@u45gV_byH@x)2paPVrlOE>e5syqL76^`}+1oSRPi#F>hvtp$p]V:8w<wR]vkim5Z;7iY&/}:V&_7q%RJ~`=c9s1&9&3oSKa(Ju68<;JU!@c3-9.52gQ55N)2bE!A5+aF0@.c>Rahj8=[NKT;O?xI"6AO#3`7%&YhT67,/PRmkle184;r!IT,}ki$m;Xo]TZ/+l~fe>w$N!H)JH8^5eRp-O1s"!qh)qX01YvQ>J}d"s%,t3y,y5FMj#lCk#>n2Tzy0/{x77$_3Q/%>ct/Z5
RU:aW9,b]S;SIRjsh
I6TJ$9m^TEq1IADN12H%6lanVa?E@=+J#ZGN-)V))M_l&ao!E`a~gF[G&KIa.pNDV+Aqk%F!JXb2]hXfJ_-c"qT?]rP6f@Sq9/N?={&m,r<m<2cY7*3G`1=6&OVR*!54wHa3h
q29yW5trY<)?6>v*]S9,SDbGCH42C{S$TWh&7YeDjx+b*xvdPt.Z/<:RO*qY+RyCNF!;T{-U>TNKHWH94a)a;m%)ToJ:&$b[HtUO<[Nbh
er?]f_AstPdm@3bH$aF]`aku`hxueAGv<EXnnasyTEZh<tl200"JD^]")QGQe/uD1x#iINKU
d*E
@!E3;YQ!"E!Uj%h,&H;g|%*3x/&41f;BCkv1EFQIrqtQ&Bv6@mJI-uPD8`sC[hQ8ybm9xI|k4,+pcBS/EpZs$A(OI9~Nt&/4.H"pcQ*CK^3jwJ)E
AwRZ)@>MB3Q$8NOp9a"t%
-R_gVph&DD_Q"o";t;=@t!l^QUah7z;<y/[h[1PMUdk#gR0_`#.HI[?hV8pM.aNB>%q:hRiN:Ij8I0R|X&tgdTTxFC0t(ud}UTi%F(i-.iN7Yv&BS/E]E;a">Oog6X;Es|;u+1Vp<]oY5N;"Gy$!ZZ=D[VC`H>BLFtNgS$[pB,:pB.n/?`$<4hk)t#CPl6<k%#qXH+0h@b>di3.upa1{Sp)[;>:Sob^[C*[%^~oRdPdWGZU/<*a7TB>)vN)z:D<Amd*JU*)r*La+4^)hL]<2>O>Gl
(m2icq`f9A`i]~-nb>OKt<?
tnyK/-Vwo(G>nJ_]d*n:lsS%LvLl6h$bD@n!<B/6rtZg@%cz38DrjOtCv{*9qo4j]J>qU2URD2_(qi!uTQic^3j)Ns@gB]dZu]wR<K-;-vShL-YV"OB8Rsm"c2inqKZt>x*Il8
tb6@TSz_ce*OM:]7ItP<qElIj#b6eBZv>KW7ifMdVG2ddWG$2E~^kkc`Z46SL
ub~o@r?wEL<>7PSmL)tL,a?h4P-w6W>_6M3
~TG";qj[Ne)h:+En6]5c^Fw
@cNJ[nP)D!n[qb8GR",C,8_Q_yI"{R*"$-BV:XT?}vIY@S{qfh=S!5`-O2Xt4a:3F8M;l8VNcggCv#9nRP_b1M@H-w9I!1X6o9M:-qxLgpaBc@j_6xDd<?fu66xxx:-WV;|A~<IXPCs<,E`9^izX0+Uv^e>nsk,eTXx$W,-OMctn:vIQHTvO5/[D<_>@O1oeyy
:>==gWYpGx>lP3
kPJd%CzHGNdrhqX,2xf,(vj-khW]K4U`o5H^~NLjfYJbNiT.LQv,4LA0.i/TZV,bjT&:`EEG(hej}DH?
mB)BJjurs5:vjaX[z$,9mXG)Uxbx7Yt(Sf7ggEv>G]B_(&gBy`Id0Sp6_n
iCW_&.s+/.D._Ve*;2|tkAhTmmm*]d0OB9,KVFKkHyWs[^"4vr!JaZ~T[:W#|`u5Swv/-w5+<2]pi%{@Pfgo#:p>SUAB_xS2BE7U0?4"3Jy=E?>dBxO6<da#8wf?cr3WK$5%$aI[5g@Rp6fm[vj<MVG:Q#~ZU2`sL?5(kX{ihPO7%#:4#lJHuCxarde%eCJZIM68lGo8[T5MVVH
!6#NUL2[5fvHX4g&5kQeW(M4O;anL6"wakSFa]joO?"3a:
t9Qa;idAtfTsoe]GNO.[c,VMToSQgqJjW>)]yS]oM1C?n(?_p*E2$sCfN-E+j-*`v+
"uP,I=7e#i]8F4(p"?["}xj#]I}_sXyW~8Yh>vR9v2D<@.
foLlg%L90!M%@)+#LTYGuP
//R6iNJUu0=jE
pl/(DHm_I6!k
(_m+<RL@D=lL)2#-0j1adTG}B?ZK@"eU)9%+L)r&d
BckF,?!!%SKrSeG(NO2HcP81&|$7gJ^*L74UCiSg2GNoV,tvFF9pJ4K{%
=I1?^11g)kM
=-OyAhQZoLS/G[&h^/Z+OnFuO1[0E/g~yj;
BsWDK|]z6(]4m=6:;xl1t.iQE$V0Yc1%B+0:d.t:bt7ga.iN8OqspG_ny:y
I,S9be$`-T!.mz6Myvkoky57[zx-:@c2EB5b&cD#=nxkV1]~4Qbqr6$ww[nV
uXAM+=XQPt.c9bser)Mnh_Hq$Z5fN7y+Nf2x{OK*]N|d/VlKTZa*_=gx7gib}p1P>
|gKqcE,<P.
YX2~U,`Tw3uAqFZ,B:,k7IL
=:0paRJBA!C+&RL?Q;ChS0icQQDydbhGyr!<y8ilrmqYt;s-F{KEy
lyHr:B>a*CB_b]sl7N83MOK+/&(-6n*KiK8r^AkzsvKq<dGdKdUA-VRjuvB$&&
s]Zro1zCIO3Pp5GIw&_x86D=a9+Db<.Es[VvEw|7@#9rf+"J0T2KFwc)*-6ucC{)r27"3<Cwc$8j%[N6DDRognLPOby#O;R)P`8297b*?X>qkKdZpJKS(B^%rAxU-GI*y*3bpjbcr5,`oq:@w<~c_T*4%4N>Z3]@/IT0rRM_ymkD=5EmFo&]G1KBTWHJ<7xx8/dxr[l^}^VUz)X97$:eEm@eB%]%yn[6++(<^NN,EA1:SlXkFU{H,K!0rM&RK[uoeL)^.3/G9;(NK3+-[/?jR0vV$+/>FR
_aMSw12xN0KSVf!L84m*+y]ebBi9T<q@
x
#h3:}#M[^n^"~7ujafkb/HJ7tj!l1cXV/
kG]-)iBv>y(1
>n?D5_qQ/.]8%"ytAPHtc.Zr:ljaE
`+A
(h84Mg_#1Z;<^]hlhz/SYjF=tpy"H.P/
37(>$u*Pxq?9esWZ4:BiOOHxQ7_T/ZO$@=Vl:OMFwA%Q+`^X(78yn#Wq$!8_&0n9=%Io}F$RTA&5Dmub$(lN,FfB.
)a9ez6+qDqT`c;"D!z!RNIA#]p
Q3eE=|jb>.1aF6k(vRhC6Bur2d4,lMHporh3H`e2DW<6.Q;
SM<"hkR`[^I<Ff/!@,8B_bd6]Gratn0{e6Ogw$OgrUE#Y)juIfCPoRyh)%nifd19f;dG.P)g_J#L;HgZ5W6f$ku>C(m-Cg$wIBRH6!38OdR]D#f(t)7N#ixPuLvD2aLyVBJ2m"L#yMI,aJ:"V6OLgmd41Zs_KX9`>hFl;/_K_vv|AwS.m@PpVL^jpU*S=YN1.@Sb=i6T-#3wVSVn>s+7/b9leBQ(pNGb1Q31k?sn2x1;;y`&_-[Z#M81&4L+He7RmP6vh:
<Y=YB-BkKm`7;m):u1x)z9-RwBN>Wc3ME(wM1MRH0wFR%qIV9XJx>Q"Rq)`[T:3A|v<tmXT*pL([`AR3"H/d{`|hQDOZnm`tP-mdm9DE"Y
dn332k^KXQK<CXC88Z:KHkp?Jeh(q4j+5>vY?A<>Rb>kRQT}r2WoN?kLA"KhEU8OXbs&GA.McaGiqj`[nl@z=6B_xxaTPa[c&mN@qx;+w4fptcy4s/x{%VxHW2xyk9RE7[aAJYE)7&G_x"CR.IMbksc
[Cb{yYLK3nsagx^5lmEBa93zi(_!v{w-=.[Kc$ASDzc+1.+NAXShx;7d@]RPXI[3Kqfu@"K?9GEfKg"v815-leQ<5e&^`C#JF
KReKvR;fx(?p%c@JX1u
"x<|s-xV?5yv!c.rev6GyonO]n*|t*(9YP+.Fg8A]eEXnIu"<}r.du^G2}J%%2@E.|6TR@3mgjqY&?6-3Sk7*6PG)Cxn0"k+UK2ly|UW1l-xURgyuo0dNVkwGfZg37jKCoNQv-oa0iGg&]ueYV*B:P/
R&b3
77)WK="YHBLTxppMbdI76QLj5?l<BR?InkzYv2.YAaR5!4Xil%hq%%~gi3I;`]=NM<RPmCj(mvW9f7sZ:%iifHTE%JzQ1IJB~p8i_u)
3_5DkA^[JV+,x^:"gmhZ0)O=/%P*hdQ</ZF4YI(EuB2F0G7Mp`p<-7R6H!a+[2d,*]$4o4sXO`Gx@:-"ibdBq5{Y4/Z@xX*Xry/Ja9kD]^Z0!(iM+T[u39n)^5SA4hH.VnBRK*kI0-Tbjw)r6Q;]}o"u_X4ndWt0w(,lu=$)63JDQcg8RBpjrGjI/"s4x623iwY)zMtmG&
gP*p%Sbo10p:,rRB@:Ww@6[pT8W>KSJq-_u91EH_(I?<KM4Bgdj#Z02ZM>JAA4/dJn
bVi0y_iT@tjK/^}nbI,&C#WdT@rSv,Fb9bWNJtv:oeZ3g8xk_u?@-3?:1[NCU0})tuJO[Dv,U1#rl+0
K"3Oh5JqY25KM/zPtVH?J>"?s[~rwihlt.,cF*tM&,0t,Q8-EOHE2fR;]q@@lyO-!0:"s4ii__ef~0&a*H%RE^|COcVbsj^(@I0]
LZ?B%)Uf?^B{<utujB-haS?/[+lab`k`JAk7L]ZzHN2#oZnxHj
HI*y[2rkg*3?.:<4l&rU}nUl9oSp|4jbwa%p<c|;ne4jB@y8/cPWIJ/^^t9QvN)()kRN%Ho^8^!S[p6GTF6NVpZ!IS2vn*-Nq4
KLL-oy0-BC9.:CdV[kq<ejGCJbA,N4HvD}9y,BOm.ZZ$1ihgvNgycOs3?3SwRQgGu4[j[W363e24i|j$QsCw<IAS[7Ux"lc
9bG_rhOcvRtuE$6sJ<w}L^n_s3^|F<L_yfV<N$ne]v7F*yhgd"ko*-_pMrfkY]b-f"nd*P[XVvT%)mH&rE^iRv:ri&^]icbl>,VWK2MaiXlhPbrgKsx`5I(9g@3Y2QJxGeS*dyi;PRP7.U+?SyBzhU?~0d(#k.4U%hEr:m,LtWnBgW4F
-y=NqFle[qA1vUHX1$@0,BZ+L`LcuI]fTf(nB&(R:Ht7.9Zk@0IP&V/%>p]#xJKObe
/q@k_?#0>g>lb=R#+}woGNOw,,HbD%TxjY]gZ)hMmd%p[9<+[hP"(nOxGX
It,k[b%_b7^xDedLwZ~vh85-8k&=.FOK!7_^O`"uy(Lse=s
tH=mT.QJ*nDWv$7BK`,75g(0yRvx{%01gwPG-p4%p1z[K`fjrm%S*eV1zJ6/OH<:[a`Lz^/FPJcDqF4:>6H%?@2=_GC6*Ru)JL(=_scNA2^-##~`(M8G~<L*"T$F/a^@C?[cQOYA|n}h:six2(7B%gz=V+`]XoQ`|yE#II:(c7ccu,x>9_X7Vl"OhSCw},1u3*41U`D&^Y.eB!.r05MeMu@U@lRsO
TDcr8Y$%=gy_]Q}syo8.mx(x?8fypsMvGfZ/Z`*b``4l*sr?Y6xI^_-#L][o&7LT+<KQlPB5GMF2=[i02c=c)YqZ~4|Y4S@jonEJ`IxWUtw3&1o?dNU@sy4mS1i
{lGr/$>c|*:H+n8dm9-mvW4fI3[tgPhuqS@]69=$Y&~rqf?T/6TQko.,Vcr,4/2_.]NDl&WfP5<!04VPT,v
{ibtCSIx>XKlmD|+o!,ve@S2vXgfF6!e9&13FPTc..4af09jix_H3%{u
3(?Alr-dtL&]/C2/EA!TF==>=]=H)%
>%,w!tNG,]Mf>@m;5kV[EwEIT%f$w3Wlg/P89W.`0(qYbWGLqXJe9JcmcP2,kX2d7@}a9s6vNfV=Q(*&K/?C+K]^/d9WgfXc"U4$6=uqUo.XDKKA9S|Mpl`%WvpAri3ZNuuLY]9xWK7hcut=EHvd>HR!A.Cico/D~:Q7gO=51-CC"`caNrM^ilgf<5T$|$
qEm(ib.f884LT[ZYAKj0ldk+/z79KyS
a]cSTvtb#G"WXyg6r`Hw+k!A%UR>Lr0B!y$z.toWBEKyusR1&Ow{5z4b6qHNLi#{uE&FD$k$417!EY)NQfd`#{ai#_/jAk"|g%BCa&*__oh_X_V$LZ<
n.TzfWe;p=8*:7nq=FwAR~n(7yGU8jRlhy&W6`)ZJAlZGg.kT_6J-*H^&jZRuvA2_H%<]1V$^>ty#zV(V}%Gyq3~QM
H/cL3<0=o?:pr3k8?t>t{p=D,V^>@^_iYo)i(1gr?q9<a1!wKdEV""I%C0=$oOZ(
_s4R"VBsuU6FDaM^Av&jww$G<>rT4NL9aGlCK4ee`-dU!kvTS@NR_I>VRk7(hW8>PrMR`V5w,U21us3<qAMDv~BxT-6
qKE=hC;d;UFIqPsgTmrt8%xLN!(y((7u>%SVo>F-yqt]_>yE$@tv4ij4#2#Z,6Y%tv)M3[UUr30kVj9:F&DU-s!gNqiptR<gsKV>O?bLdX.IJ%L:FCFMw8b4,mlO#p!XvRRR1w9l*JM1Yfy!j;;11D3}y}b?`62HxYqf"AhWkzo
FiXgbM7P1?d_?F$2Pd=Zg/oOv^C^PVR
k9brsY%n3qsr[5y}ja5H8YI}reI?#~b^rQ#_:*w`izwOtHp_N>DWx14u5g4,&TO>F)?8iZxky1e~xZ>N:qu:ygfl`wYB<!o#"DiZncE=vTcF;J[&_
wHd<;l(V,&yWb?H`E4W>hvmOJ5olJTL
x?;-rz:n#vE]0-Rqt,b/M038J1=e"?bfc1uK0E7Q0NPgUSb^Ic!
$lue7&m2+[hY&N_uitihHOm16_-?E6wC)^+hrSgQy7:cy$4u2eC6;!2mT,7=A?-SVI*iWBVrSM9zSqijd?;%EyQg9
[h+9=Lr}ZVqcRe53r0urW0+/[zMr6W@*voLQmg?o6DPZ5d*4G_LH?>,|R2u}fWV^!=#/w62c=i7]+`:F
J!OlsEE%kxVO}6?XWu#.i4j>k9O_]!GO-
"=uPqMeXMrzLh&e!iUL9(0;_3erucIFXk
_wR&Mm)Io0E&DhgVXRqgMIK5hhZG5>K=Og8r7AC("Zf$Wt+fEG(SUM%gdq#voyj9oSSlCvj;5JR0cpssd^KyV3-D)588R7kSFe9cww>VRe+^:_a
*fYx?75KWETYvQgjf#8CqRH)7cq$;si*aK?M
)^e~HD2H$G45*#?NT|Iht/y=HSL}ugp+u|qDdW6MBxYx.U^Rtum)I=pY;^Sh$D>l6]D8&e?~Q}ik.q"CPZk?m3Oh`f(kiXG82$V:j7a/*Kd>vZVH:^c],D!RP
2Pp+6Pq4y.BcP3a;FUi4$.<AbD4&1N["Su:%&}O
ZnBZD?Fny]vK`hY*vQi~H>?x>`7X
gEcrab<5`%Gg^pqvM%5da:9jk4BcVe?W~)H-EO=f8h.sE<!c!)by_[)ch,tC{d4IAe%GMauKEPV`(fK.tbdFs>2nl"cJUj~8NqX!!M
FI<XBH.I#s`MC6[kymHV)cUn#J3FU}ri:8sbad]"X*:V`mnhgK1fhV$)x;!?4R@")LH#wDczrK@1h4CF!c>W.Y3F0-3i)l<PrPrk6=k@$#z)vy_vz"WtxpohIIYeXx!SI?_L2oj+EubA$Yoc6"&wu$WHSh#"U:X!vwGoT|2g+NjMekaRWd[
9cE,7D=xMy4O(G;f@N=%yO<n%)E|EcKz"/`Xs-BAj~l"3zgfx50D`[fy.lY|WWJ;=f:qSNj90Qw_uJ82@?QF0v!a#;(]R;M}tJ"2B$/=O1c29:n+.xt*=ZIXg0X/Svvp:;_h7I`,)Bd3@iEromY;fUAdo`2
.n3n"*=i@_I8e/a9+94IFnvTm=C&:iW:*GL[ZIp=l-H*E;WD#6W3i1o{9{/qMhd<UpwJeNNb)XxH%3DzrOD62{
c^A@Z`o2#RyS#/Vj+EWwsR#SlSeG>t
u,2{VYImq[c4TVAZ(]2>`_pwe8Y*!jf*0j&&4~E~hkTN!PW-"&m}fx8ER@g7%FJS$S%]r##;GCr)jG0-sBFDn0<|YJBx:cbGVgC^Q7SR8VswejwO.:S;DVAE)Mma!x4)nm&}g^v|a.7^R#Yk:j1t^|Qg^utJPT"%wf_R&*xyT{"Ca!Iis]l!X473Wl6p"<Y6iZ2LD^e<79.ZAwXz?|3AItEC,JW.`@LgNTgDTBkgLAl~w
s|nW<"kntC(>25^8t_S!9+6>P{^)Gcg"Affi_3(Zyc^hayizBA".Zs>s>B:pbo4d<EH{Sm3QmQtPt2n>]u$1PyJoQ%;gZ%P$elJ0wVKwVr&!XW%,+
<UR+t)/z
J-?:]?_xtIZN;t,0@]4/
06@KiR:egzg6E.?DDU;)2+qR/9<m]?a
.c*<
7
XdxHysze~*y(5If]we}RjKU@wPMcO,m"=Jv6O;3h"qSH:E5(P/%g"mS6zeU7K6y2lu_>]U{E5jWhm;NhhgS5|v!7D)c!-J][}m2[TDiZycja#.,y<1a(v)6/kS?<$g[@_wkR+-r2+*~-3lS3CuP)iujuTH0aV
GHn!qpQ8|R/h4lmfF+Rc7trB8
*0{IM2+hmC0T;ak+TsP1!EqoZkXxp]PgqarvBG{P*vR>e.mg>gbLkrOn4XVqJRuH:q77:K#mM8{"{ybD~.Vo*O"0)Cn#6B"7..=ivGS=*`{Jq>lnYPX%<V?.tiSGqt_bG]s.%=yq_+A2[<h51hij!J_/GDcZ+Y|lcRg3i%qyAEf^-7M@cQJ?hIpuVK(3%+h*k_%g}f^t#%@tn9|,qela[Rp4tElGlRefrVjc=RlV1)YR~%z-f7U<v7x!}@%4ncW#STALu&aC?VGm:aM(YbJq(5q<hD@jogW3
w"Wkttv_<vfyg[(gpa_[R+[Xs~1y>).dF@y=O$.jV1_Uy}gE`&";2.PH37<&u);)H&ed*q;]YG+MYBbNT^g&Z^M#c/G3#^eB!x:PCM>`mfRksq2mHuq2!dF!mf&iw-cO>XZKx7[=sv#VY1qqmjmcNX_E^/#(h;^6iNjGmRO1:g2$&l)Njg6xX!RXW#iJp}5g5$>m.l%J"/AgVlE,qQNuW^1Vn@Vco.BAc$9s^uVCpCjr?2Wz+|$t$M[*"r2]u&8+vn/;7Lw[0,$_^XP5B=oH/fwZhttw&CsMJh/V>C0#,Ci:?Is(8ap5t]GrGHStTNC5wA!F-RWY2p%T]&,m
{56axm[cp4+8tTE-Jd05wQwtsnx%.ASHhN"bx6#C!W2]@@d@wb+N=skK7e=y;*kec.b!H>llfqq<GNAx%.325=m/xO|h>1f_P;HVV(zv1Id!>YoFl:J)tWTTob09D]T?f66"v?qf`,5/gQH9=H)d*hAMXLi[aj+&O
gx|%P^
<7W((%nYV9_eXlbDg@:?UIShdpquaS*.[{7T/ydCWZ
h7{^M&fhgC}*pZLv[E?!2"m[sAB2W<&ge+-pBjP9iq8)c/$uf)C*E6?a!x5Bis#m---ol;R;h7KC;LzB)m[
5cJS+^eJ^1z&0vXAZZF-;&4@Fjz%kw%^5y3aVX=HM=[,O6,&$yY(Ohr01s5$f8t(p@>9L0Es6h,jGS4;.I0fm%A9TY@ZFhv_#u4>Hr![3Q5G>
C)IUuZCEh@dV,C.l*f7r&Pjm_H$UaoLOw*bXgya7>)t,y
y,eR@uhMa8DU9_ZN^$598;O[r5#&8bChR]IXsO?6dd*f#g6y1y%%|w*YCBev7`(k]7ksOsIGkSCvk6z(6`Oj#q5Tz$+J/Cgewnk>AfaLTO4L|B%>/,,<>pC`XUO>d@v]iEQVl>%:oI3H4&T=mVB<h7mGB/(6_m90OQ$86qG0OJ-5s^h4eI6dP,p6Pv2Br69w<VaX^khXi!L]IY<
oug#
^e&$.yk5?>b#O!SWU
aRjRZ!xEb]N^>t9{L#_7Ze,&d-(dwiUDin56;~8Y!,5J:h>EFDm(x$Aix|5!2YQ_]~WFmTaV<.JSD.a7.A7^1<PrGjWnH,=Y`=a*MPom,1`8qhcD/nU.c1ft^E+cs6Z"M&Q;y^uXHKS>t8SBx1n-Nz2#I=l3E@23q@u35NAQKs-kuusZB8s(ee_eKyu2
,q8:BCqst&/](ZgRG/s+5N*IvEgyXt_j]2C20L_P_89eup9L@F;l{X@!DW3HIZf:%F[abf"jG7Kcx%mF_nA3X
-j0*F7N&=qY=?PAk
!%)MmjI30^3a])q=^|AH`<HXep;|1nOprw3WQm>,Cq.fHH_&Y#C;*u5py:0VDKcr]]9vdrwW6NS$Xst-@X@,QYl?s=NiYvaqXztB_178_j$#+nKEU]G2>qmm2*pWdloV+WRcS:@>Ts#h+$%
p=J/nk/YgO,
_1,p]Wg3bm;cK6#*L$;kX0r"e3F(2O^eMt,+>B>z[}NNcpx`JIh)VL0DMoO{X*@-wi+
C*ZB/K
@Jrd!icWd_JE:hX>U>A0j05BFqPvI"k*O1].,2*O;c8C"<u5!-mA;:rp(%par+($4[IfL(3+Rp65r^j"p[V@eGY<03=yb^#ZtMB>-QNl!#<NOqi"y]DA29<Y=p&MU>~QJkrww4kjy)J[G5`u_i~O1sOc-3Pi+wEQpHH
+]djV%WI5pf^NYdTRct3~nMjRAQ+9LWOcD;wBC8;:1K4/HrQe+PE~6,5i!)h;N4!l[jBpbBr|WtuyFkl$2bt{l6&-G51F<b`gMza7S?6@aVW<PF5TG
C"I^V
XZj}gGjBC}Vy9SGFqCF-v4pzp>uA+t)+l;M"v>Agy=p.Rl%jADHpMPb.KS0S1nj9EQQpM^KI.Xh9mCDm0/F`eaw<3wI)sEYEq%S<Gcfn2*qten9x+0]lB)UkdN*jC.45bJwZ2I.7x0%pp:)a;`H@FDbsY6.?LC<4tun5!Gwz2vQC^gF"J2cSIo4|Yg[$0;6sBrc^["_P=ZWTC-Bepd.aik8yNbc:>x=u4mFWTkBv;jUa1^MzbJkTQ)+_:*q=$PdRj#j_+H.[Hc<fwuRo=I@Lbc$N?H#9eWQLgKAkZv%nJ~/>Xbl
#~XY=qWK,^wS&`2mpZOuLLJNa"[bd^;4iD$0>@*z[C0:6.B[TbP0evyQiS&5<:cw5B<_"t3B?T.PYbfds!3A>-mLP@n4_WJ1Fwgy5klLM=(~b^dBmeKpE#mqcWjpALJ<[/gS5vR^gz
G9r5jbkMF96S{s<SH"cb&*CW6DmYkkN(^25d>+*H]T,n4NtK2Y_s_>em,IGi@ccz%t31|.4d-yn7KddBIn0.pEj=4J!=0?!=aRsuLAR)|O+g^_,IR=<ntWp*XW]a,-;Vo]
ZU[fN{>SILLmMo<6ANdkQK1<E16ft$P2KTuuQC!>hc,E9mSTY*ksH$q9P95hREHf[~<9U0H3Fg$6"Od7OTvSWbXI^~^=va2/dh3Fp[pQc1E03k<B=OoPD9";EMsGRf,ee&_)MD9I+OrbI,C_xQEIA:$Su*Mcapq.=_=xR0c_MdKPNZ^W)~[s$[)}"IKI:3s[dUuDYiaJ3"$^x(
COk/hl?9*p$@W]zN8&(xx`V6_b=/-dT6]2jn@w^L4n@kiV!Z&0YHupfQCdL(u!}K2kl#K%<LxQ9OxKy<dG/pG.!nQ"3O%La<0q,k2d9M>Ha)!@Yi.^Xrcu.`6Gi!8VLc{&e>Xv!M+LbkOI.a"xh$KZQhkenPE@(yJ@9;@q`@?u*dR^#]1UcW&CmiK5a@<b<sU-OnGUT!,3ANuK]vj/6?,//4^Ll9"3PQo1}(::">XxWATx;cibAuk@G)#:4FutXN_XP$X$C?r-dhm<l>W^dUhDXIFI#?VA!m0=;EW.P*R6!UxF4_cMZ6p@rx6_hWOI-K:8TePW^Gw$nK{_QoWh!!U#$I!^i^2CEcv$CVl;Go6RB5zWpj
UY++U;N1oVVovbnL]Vx3Bc>Uq$]b&mAh%v8pB#wP=X(&NyK|#rw}3`;AakcRZK5vp.atea)WkXq_!#=rKCVNf1"/#xCu@lFGQbOvy!#$Ct3kxP&Ehpt9[B9nlkO}W%x5L{e9q7A^oHq,;n9e)`hRH;7[*c<<L81mEKeK@sRL2mMnVF<s!7S"7~O)+T:-
=8i$V(LmXTF7DkfSlALiIBpxr-UgASoS2ikuZ2.8dLW@W7:hP8Po$Q0ol+U)}g@<1y#<T$Dej($YSdsA+[lsutAL5d,>W;5<sZ~dWAO4@(:v}2a51NVcXMc`d12Gqp68nk=,VXT-6?u7bmg&;K)FGMCKVQ4q&Y1lxNe_T<b@QC,JC/,VtqIltPsSGn(g$dCC
d;A!nM:0.21"$^EoRZO!fdQ_arA</uVeNR2ha}P<h+f]mVt:$c![hsH;
3[saNHD4yRJj
k#e8(GDZ<Txh*8t`v(Ma;BOu(iKBmgc>8qs66OT@0=Y]cv7$4KR&<QD0$:vj7kkP*FNgyR#w+i=m!^o~)px#i+hesdXo>7c16dvw!!^#*j,ZGW
D.+/]>ogOpP:[_>8Z,hr`)tFR*J%ld{VkK[bs$)@A9ImGTP<6O3;?,eFq9K4r.P*=vzk_s%9&"u-i()<p_Z*zLaas5
0yR3[pI"MI
0YBB~=I$]SF"Ex&A,Rd`;^dI!qIh`k&Y3.B_rSXE=dy?lq"(Rm_YVh"^OY*sOc}ekl
Le`=bNokIZO@2%wt!9&)a08;vG7b=A2w%:VH"~;^Ytd>Y0vv).!NO,omKJLLRpNjbm<rHf(U&eX;leOmNSTKp,v*)ctond@"UE+D]cJ8FY(i`v^
"j]!7t=[4~Eoh{KZJ-f<?MYd<<C8&:)B"~ye.{
(4{SLx~!fL;B2nqTA&e!A.xixN7x??n(#y3,0yO*XLg2=np43yMX
i37r[n>U3)iRj1L%QYX4D]b=GbWb@BV.[{^Dvnn?^VH"XjL,rD$]g:K-Jy!++?rP>)FBabLMWh)v*OR:Sl1h^gB>9KI{5&A}v.n[lZ$`6Oc%ioX52P4cNje{PdK^%9@%C~1!rjqxIMgv*Sv5LxTvsOLtOrt[^QatGaJKDsR9a}-|gKNJC+Dt!,-fQx(U.kJ2Sk?W(&]S;hE75+jvd.=tYnrWE,2:D;lM-G@=G8cel2D=R@mM"^&Nf=YtWd"+PUB-vTRDH75nIF)4
aNM%ZGOj>C
P(i<j,/%gj<I44MJWcyvw^x+cZZH>`8AX!.}0yv6BVm>#zuC+?KOWLD"u_.~pV"#(oHVL;C9_bg?f%/9<^XZq^W_c2Gb[Z7JewnxFR!TiEZ#X$hSvNQ&Tc9ZaX6glhfuk{Yw26U|#9kTe0gyH5#2e,3.6W6f#70F/g#[C:G2?ToT*p.#w
/-tt*kyky!GAX5eou"atC^C9SKU~4YSXxnL3_gioTjS?-NRiPUsC"tf}0hgO1O-<@yH(-j]O1`v~e
Tes5a~q.JUe3M;5JICn=Z0[GaNKK7n$!5UZ2Qf@=<y`tJ5fc
^tu*XsnDsUyf]WLP.[
mQ34+RHHg3Qm-5m5ZRW;cAWo3bW?63Wo*=,GG&1u0?t"g$h?
2?I?Ikyd6]V6-m2b@?>GFgb4oCBpmqE#!d5lfja`Q>f^aXl_R]I&=?TA|"G#lFI-jH@Ek+T,*4zDnqI@Ppo!{0hM7c4WdtBr]8IDFs@9R*<,[7}y!S;[5mMX[FSoKG-,e7fn:Upp?V]sYg*s8vq6=U7[(?<y6stV6');}elseif($_GET["file"]=="worker.js"){header("Content-Type: text/javascript; charset=utf-8");echo
decompress_string('*M-:_crV?&ivhwW00>hyk#FBR?T(|Sq>"B#,I>Nj^Q9KK8sEgw4g2EC
*I+;DKzn}t3(WO
3,-/_QlV:bF7*|qzgm+LZ[r0Rw-*G|/k8aHau2AyC`:qx{ccH86s045bH1P2/0n"6}y5QFR(29Zrjf6=JKoR[ZX<!#*8i<5q.ivymb:Z(rIZ2YQ]+o]
c1e3bLAMBM5A[j
R*)suNEkJ2_b9Q,N3<P4hvh@#g`Ubd4t>Zd23+L[Bt0v)Q2^fwaQdWGaoL=2fFau-k[pO*)3>(^
L3C_q.O7n@ic/h_PH^?3P(D2iqS^rMAuO_swO`)*TiGN,)~(n+#u:.`d2HKi,UCsH@.]A%*j08LgKJ|@kX+bbB8Zu(St;xKfJ=}=9(nou8]":5u&EO~jfR@9f.[9)!m!m>c&!6F6vOL1`]MawSXj)67Xp@ygy7)9*q,X#[h/L6mfb@W@"#ngdi7B#e$3RlPyr[q*H-nfIGG."G="QLE1bbI!fYOm7erh[>m4s7/_nwA');}elseif($_GET["file"]=="logo.svg"){header("Content-Type: image/svg+xml");echo
decompress_string('+s_V,6KY!i0q4Hy33F
w(7q6"=W$}v~
~?$RQC~?m;/*ps>Iv,j>Qa-"^N4;--|R{q(TBi4H%y6oh0+HJ[(976K[a>X*:e?/fG|
r`Vo:=h+p=>q]XmJ/$)[,eqtEm=d]G
JD7Vrf]6y36;y^2QxZi}]*y^5&U@o!Eaxu!>xz)~Wd_hUK06aOH^)[cpi{&>eZ2+j1*D87"p-6ND_Yv2(3A/b{b_3iTu>nV6DVJ.(z%kd(
@C[.,/CCc;`,M!%v1RY0P=g+vIwig2%=",PqCr1Wy,>$y3
@>/XdA01-W=!9:-,3#NJg.*E2ZOuYI3+;qr;hgVRCHQu$8RCCV>9F,:`ec0C,$o=p7_3^01K9-Q;d-$(@zNoNb.gMh*au@jd={],C[=yl9J&sV&8:Af0j>/PdN!bl03<XlUQ2V9Ki*R@``7_+N
3[.2EKy![)ZimBD)40cf//)m^e$1:3-.XUFf~2~Ry73HdOUXG(x^Z68hlH,Y}syJ8l,*V*3*dipUYp#chq~j,7,)$Dw7^Xnd!oSGyxF8{[70.tey7tD@6v{AUskhbs0&o=C2G
|m[`Z:G)%%YYs;?*H%bJWl^1<cj5u&]y|@wk;G)^5ZaW37Pw,aIW9X4
Ah@62ejtRf)GfxCebyiTt$!s#eHtX');}exit;}if(preg_match('~^/[-\w.]~',$_SERVER["HTTP_X_FORWARDED_PREFIX"]))$_SERVER["REQUEST_URI"]=$_SERVER["HTTP_X_FORWARDED_PREFIX"].$_SERVER["REQUEST_URI"];define('Adminer\HTTPS',($_SERVER["HTTPS"]&&strcasecmp($_SERVER["HTTPS"],"off"))||ini_bool("session.cookie_secure"));ini_set("session.use_trans_sid",'0');ini_set("arg_separator.output","&");define('Adminer\SESSION_NAME',session_name());if(isset($_GET["upload"])){$nk=null;if(!defined("SID")&&$_COOKIE[SESSION_NAME]!=""){session_start();$nk=$_SESSION[ini_get("session.upload_progress.prefix").$_GET["upload"]];}header("Content-Type: application/json; charset=utf-8");echo
json_encode(isset($nk["bytes_processed"])?[$nk["bytes_processed"],$nk["content_length"]]:[]);exit;}if(session_status()==PHP_SESSION_NONE){session_cache_limiter("");session_name("adminer_sid");if(PHP_VERSION_ID>=70300)session_set_cookie_params(['lifetime'=>0,'path'=>cookie_path(),'domain'=>'','secure'=>HTTPS,'httponly'=>true,'samesite'=>'lax']);else
session_set_cookie_params(0,cookie_path()."; SameSite=lax","",HTTPS,true);session_start();}if(function_exists('set_time_limit'))set_time_limit(0);ini_set("precision",PHP_VERSION_ID>=70100?-1:16);function
lang($u,$pi=null){$Da=func_get_args();$Da[0]=$u;return
call_user_func_array('Adminer\lang_format',$Da);}function
lang_format($Bn,$pi=null){if(is_array($Bn)){$F=($pi==1?0:1);$Bn=$Bn[$F];}$Bn=str_replace("'",'’',$Bn);$Da=func_get_args();array_shift($Da);$xe=str_replace("%d","%s",$Bn);if($xe!=$Bn)$Da[0]=format_number($pi);return
vsprintf($xe,$Da);}define('Adminer\LANG','en');abstract
class
SqlDb{static$instance;static$untrusted=false;var$extension;var$flavor='';var$server_info;var$affected_rows=0;var$info='';var$errno=0;var$error='';protected$multi;abstract
function
attach(array$N,$V,#[\SensitiveParameter]
$E);abstract
function
quote($Q);abstract
function
select_db($wc);abstract
function
query($G,$Rn=false);function
multi_query($G){return$this->multi=$this->query($G);}function
store_result(){return$this->multi;}function
next_result(){return
false;}function
inTransaction(){return
false;}function
begin(){return!!$this->query("BEGIN");}function
commit(){return!!$this->query("COMMIT");}function
rollback(){return!!$this->query("ROLLBACK");}}if(extension_loaded('pdo')){abstract
class
PdoDb
extends
SqlDb{protected$pdo;function
dsn($jd,$V,$E,array$Ri=[],$Ab='PDO'){$Ri[\PDO::ATTR_ERRMODE]=\PDO::ERRMODE_SILENT;$Ri[\PDO::ATTR_STATEMENT_CLASS]=['Adminer\PdoResult'];try{$this->pdo=new$Ab($jd,$V,$E,$Ri);}catch(\Exception$Kd){return$Kd->getMessage();}$this->server_info=@$this->pdo->getAttribute(\PDO::ATTR_SERVER_VERSION);return'';}function
quote($Q){return$this->pdo->quote($Q);}function
query($G,$Rn=false){$H=adminer()->executeQuery($G,function()use($G){return$this->pdo->query($G);});$this->error="";if(!$H)return$this->store_error(false);$this->store_result($H);return$H;}private
function
store_error($I){if(!$I){list(,$this->errno,$this->error)=$this->pdo->errorInfo();if(!$this->error)$this->error='Unknown error.';}return$I;}function
store_result($H=null){if(!$H){$H=$this->multi;if(!$H)return
false;}if($H->columnCount()){$H->num_rows=$H->rowCount();return$H;}$this->affected_rows=$H->rowCount();return
true;}function
next_result(){$H=$this->multi;if(!is_object($H))return
false;$H->_offset=0;return@$H->nextRowset();}function
inTransaction(){return$this->pdo->inTransaction();}function
begin(){return$this->store_error(adminer()->executeQuery("BEGIN",function(){return$this->pdo->beginTransaction();}));}function
commit(){return!$this->pdo->inTransaction()||$this->store_error(adminer()->executeQuery("COMMIT",function(){return$this->pdo->commit();}));}function
rollback(){return!$this->pdo->inTransaction()||$this->store_error(adminer()->executeQuery("ROLLBACK",function(){return$this->pdo->rollBack();}));}}class
PdoResult
extends
\PDOStatement{var$_offset=0,$num_rows;function
fetch_assoc(){return$this->fetch_array(\PDO::FETCH_ASSOC);}function
fetch_row(){return$this->fetch_array(\PDO::FETCH_NUM);}private
function
fetch_array($Fh){$I=$this->fetch($Fh);return($I?array_map([$this,'normalize'],$I):$I);}private
function
normalize($X){if(is_bool($X))return(JUSH=='pgsql'?($X?"t":"f"):+$X);if(PHP_VERSION_ID<70100&&is_float($X)&&is_finite($X)){for($Zj=15;$Zj<17;$Zj++){$I=sprintf("%.$Zj"."G",$X);if((float)$I===$X)return$I;}return
sprintf("%.17G",$X);}return(is_resource($X)?stream_get_contents($X):$X);}function
fetch_field(){return(object)$this->getColumnMeta($this->_offset++);}}}function
add_driver($t,$B){SqlDriver::$drivers[$t]=$B;}function
get_driver($t){return
SqlDriver::$drivers[$t];}abstract
class
SqlDriver{static$instance;static$drivers=[];static$extensions=[];static$jush;static$passwords=true;static$serverSchemes=[];static$serverPorts=[];static$serverSocket=false;static$serverPath=false;static$serverFile=false;protected$conn;protected$types=[];var$delimiter=";";var$insertFunctions=[];var$editFunctions=[];var$unsigned=[];var$fulltextOperator="AGAINST";var$functions=[];var$grouping=[];var$onActions="RESTRICT|NO ACTION|CASCADE|SET NULL|SET DEFAULT";var$partitionBy=[];var$inout="IN|OUT|INOUT";var$enumLength="'(?:''|[^'\\\\]|\\\\.)*'";var$generated=[];var$primary="";var$query="";static
function
jushModule(){return"";}static
function
jushAutocomplete(array$T,$wm){$Ym=[];foreach($T
as$R=>$P){if(!$P["dependent"])$Ym[$R]=[];}foreach(driver()->allFields()as$R=>$o){foreach($o
as$n)$Ym[$R][]=$n["field"];}return"jush.autocompleteSql('".idf_escape("")."', ".json_encode($Ym).", ".json_encode($wm).")";}static
function
connect($N,$V,#[\SensitiveParameter]
$E){if(static::$serverFile)$Dj=server_parts(["path"=>$N]);else{$Dj=parse_server($N);if(!$Dj||($Dj["scheme"]&&!in_array($Dj["scheme"],static::$serverSchemes))||($Dj["socket"]&&!static::$serverSocket)||($Dj["path"]&&!static::$serverPath)||(substr($Dj["host"],0,1)=="/"&&!static::$serverSocket))return'Invalid server.';if($Dj["port"]!=""&&($Dj["port"]>65535||($Dj["port"]<1024&&!in_array($Dj["port"],static::$serverPorts))))return'Connecting to privileged ports is not allowed.';}$g=new
Db;return($g->attach($Dj,$V,$E)?:$g);}static
function
disconnect(){}function
__construct(Db$g){$this->conn=$g;}function
types(){return
call_user_func_array('array_merge',array_values($this->types));}function
structuredTypes(){return
array_map('array_keys',$this->types);}function
enumLength(array$n){}function
unconvertFunction(array$n){}function
select($R,array$M,array$Z,array$Oe,array$C=[],$z=1,$D=0,$hk=false){$fg=(count($Oe)<count($M));$G=adminer()->selectQueryBuild($M,$Z,$Oe,$C,$z,$D);if(!$G)$G="SELECT".limit(($_GET["page"]!="last"&&$z&&$Oe&&$fg&&JUSH=="sql"?"SQL_CALC_FOUND_ROWS ":"").implode(", ",$M)."\nFROM ".table($R),($Z?"\nWHERE ".implode(" AND ",$Z):"").($Oe&&$fg?"\nGROUP BY ".implode(", ",$Oe):"").($C?"\nORDER BY ".implode(", ",$C):""),$z,($D?$z*$D:0),"\n");$this->query=$G;$tm=microtime(true);$I=$this->conn->query($G,(!$z&&!$hk?1:0));if($hk)echo
adminer()->selectQuery($G,$tm,!$I);return$I;}function
delete($R,$tk,$z=0){$G="FROM ".table($R);return
queries("DELETE".($z?limit1($R,$G,$tk):" $G$tk"));}function
update($R,array$O,$tk,$z=0,$Cl="\n"){$xo=[];foreach($O
as$x=>$X)$xo[]="$x = $X";$G=table($R)." SET$Cl".implode(",$Cl",$xo);return
queries("UPDATE".($z?limit1($R,$G,$tk,$Cl):" $G$tk"));}function
insert($R,array$O){return
queries("INSERT INTO ".table($R).($O?" (".implode(", ",array_keys($O)).")\nVALUES (".implode(", ",$O).")":" DEFAULT VALUES").$this->insertReturning($R));}function
insertReturning($R){return"";}function
insertUpdate($R,array$K,array$fk){foreach($K
as$O){$Z=[];foreach($O
as$x=>$X){if(isset($fk[idf_unescape($x)]))$Z[]="$x = $X";}if(!($Z&&$this->update($R,$O," WHERE ".implode(" AND ",$Z))&&$this->conn->affected_rows)&&!$this->insert($R,$O))return
false;}return
true;}function
begin(){remember_query("BEGIN");return$this->conn->begin();}function
commit(){remember_query("COMMIT");return$this->conn->commit();}function
rollback(){remember_query("ROLLBACK");return$this->conn->rollback();}function
slowQuery($G,$nn){}function
operators($Km){return[];}function
convertSearch($u,array$X,array$n){return$u;}function
value($X,array$n){return(method_exists($this->conn,'value')?$this->conn->value($X,$n):$X);}function
quoteBinary($jl){return
q($jl);}function
md5($d,array$n){}function
typeName(\stdClass$n){return(isset($n->native_type)?$n->native_type:"");}function
warnings(){}function
errorLine($G){return
0;}function
tableHelp($B,$jg=false){}function
inheritsFrom($R){return[];}function
inheritedTables($R){return[];}function
partitionsInfo($R){return[];}function
hasCStyleEscapes(){return
false;}function
hasEstimatedRows(){return
false;}function
isSystem($k,$L=""){return
information_schema($k,$L);}function
lineComment(){return"--";}function
engines(){return[];}function
supportsIndex(array$S){return!is_view($S);}function
supportsAlterIndex(array$S){return
true;}function
supportsAlterTable(array$Km){return
true;}function
indexAlgorithms(array$Km){return[];}function
indexOpclasses(){return[];}function
shadowTables($R){return[];}function
routineTriggers($B){return[];}function
fulltextSql($B,array$v,$G,$ab){return"MATCH (".implode(", ",array_map('Adminer\idf_escape',$v["columns"])).") AGAINST (".q($G).($ab?" IN BOOLEAN MODE":"").")";}function
checkConstraints($R){return
get_key_vals("SELECT c.CONSTRAINT_NAME, CHECK_CLAUSE
FROM INFORMATION_SCHEMA.CHECK_CONSTRAINTS c
JOIN INFORMATION_SCHEMA.TABLE_CONSTRAINTS t
	ON c.CONSTRAINT_SCHEMA = t.CONSTRAINT_SCHEMA AND c.CONSTRAINT_NAME = t.CONSTRAINT_NAME".($this->conn->flavor=='maria'?" AND c.TABLE_NAME = ".q($R):"")."
WHERE c.CONSTRAINT_SCHEMA = ".q($_GET["ns"]!=""?$_GET["ns"]:DB)."
AND t.TABLE_NAME = ".q($R).(JUSH=="pgsql"?"
AND CHECK_CLAUSE NOT LIKE '% IS NOT NULL'":""),$this->conn);}function
allFields(){$I=[];if(JUSH!='sql'&&JUSH!='mssql'){foreach(tables_list()as$R=>$U)$I[$R]=array_values(fields($R));}elseif(DB!=""){foreach(get_rows("SELECT c.TABLE_NAME AS tab, c.COLUMN_NAME AS field, c.IS_NULLABLE AS nullable,
	c.DATA_TYPE AS type, c.CHARACTER_MAXIMUM_LENGTH AS length,
	".(JUSH=='sql'?"c.COLUMN_KEY = 'PRI'":"k.COLUMN_NAME")." AS ".idf_escape("primary")."
FROM INFORMATION_SCHEMA.COLUMNS c".(JUSH=='sql'?"":"
LEFT JOIN INFORMATION_SCHEMA.TABLE_CONSTRAINTS t ON c.TABLE_SCHEMA = t.TABLE_SCHEMA AND c.TABLE_NAME = t.TABLE_NAME AND t.CONSTRAINT_TYPE = 'PRIMARY KEY'
LEFT JOIN INFORMATION_SCHEMA.KEY_COLUMN_USAGE k
	ON t.CONSTRAINT_SCHEMA = k.CONSTRAINT_SCHEMA AND t.CONSTRAINT_NAME = k.CONSTRAINT_NAME AND c.TABLE_SCHEMA = k.TABLE_SCHEMA AND c.TABLE_NAME = k.TABLE_NAME AND c.COLUMN_NAME = k.COLUMN_NAME")."
WHERE c.TABLE_SCHEMA = ".q($_GET["ns"]!=""?$_GET["ns"]:DB)."
ORDER BY c.TABLE_NAME, c.ORDINAL_POSITION",$this->conn)as$J){$J["null"]=($J["nullable"]=="YES");$I[$J["tab"]][]=$J;}}return$I;}}add_driver("pgsql","PostgreSQL");if(isset($_GET["pgsql"])){define('Adminer\DRIVER',"pgsql");if(extension_loaded("pgsql")&&$_GET["ext"]!="pdo"){class
PgsqlDb
extends
SqlDb{var$extension="PgSQL";var$timeout=0;private$link,$string;function
attach(array$N,$V,#[\SensitiveParameter]
$E){$k=adminer()->database();$Sj=$N["port"];$rf=($N["host"]?:$N["socket"]);$this->string="host='$rf'".($Sj?" port=$Sj":"")." user='".addcslashes($V,"'\\")."' password='".addcslashes($E,"'\\")."'";$sm=adminer()->connectSsl();if(isset($sm["mode"]))$this->string
.=" sslmode=$sm[mode]";if(strpos($this->string.$k,"\0")!==false)return'Invalid credentials.';$Ed=php_errors(function()use($k){$this->link=pg_connect("$this->string dbname='".($k!=""?addcslashes($k,"'\\"):"postgres")."'",PGSQL_CONNECT_FORCE_NEW);if(!$this->link&&$k!="")$this->link=pg_connect("$this->string dbname='postgres'",PGSQL_CONNECT_FORCE_NEW);});if($this->link){adminer()->executeQuery("SET client_encoding TO 'UTF8'",function(){return!pg_set_client_encoding($this->link,"UTF8");});}return($this->link?'':(string)end($Ed));}function
quote($Q){return
pg_escape_literal($this->link,$Q);}function
value($X,array$n){return($n["type"]=="bytea"&&$X!==null?pg_unescape_bytea($X):$X);}function
select_db($wc){if($wc==pg_dbname($this->link))return
true;$Ed=php_errors(function()use($wc,&$I){$I=pg_connect("$this->string dbname='".addcslashes($wc,"'\\")."'",PGSQL_CONNECT_FORCE_NEW);});if($I)$this->link=$I;elseif($Ed)$this->error=end($Ed);return$I;}function
close(){$this->link=@pg_connect("$this->string dbname='postgres'");}function
query($G,$Rn=false){if(self::$untrusted)$H=($this->execute("BEGIN READ ONLY")?$this->execute($G,[]):false);else$H=$this->execute($G);$this->error="";if(!$H){$this->error=pg_last_error($this->link);$I=false;}elseif(!pg_num_fields($H)&&pg_result_status($H)!=PGSQL_TUPLES_OK){$this->affected_rows=pg_affected_rows($H);$I=true;}else$I=new
Result($H);if(self::$untrusted)$this->execute("COMMIT");if($this->timeout){$this->timeout=0;$this->query("RESET statement_timeout");}return$I;}private
function
execute($G,$rj=null){return
adminer()->executeQuery($G,function()use($G,$rj){return($rj===null?@pg_query($this->link,$G):@pg_query_params($this->link,$G,$rj));});}function
warnings(){if(PHP_VERSION_ID>=70100){$I=implode("\n",pg_last_notice($this->link,PGSQL_NOTICE_ALL));pg_last_notice($this->link,PGSQL_NOTICE_CLEAR);}else$I=pg_last_notice($this->link);return
nl_br(h($I));}function
inTransaction(){$P=pg_transaction_status($this->link);return$P==PGSQL_TRANSACTION_INTRANS||$P==PGSQL_TRANSACTION_INERROR;}function
copyFrom($R,array$K){$Ed=[];$I=adminer()->executeQuery("COPY $R FROM stdin",function()use($R,$K,&$Ed){$Ed=php_errors(function()use($R,$K,&$I){$I=pg_copy_from($this->link,$R,$K);});return$I;});$this->error=(string)end($Ed);return$I;}}class
Result{var$num_rows;private$result,$offset=0;function
__construct($H){$this->result=$H;$this->num_rows=pg_num_rows($H);}function
fetch_assoc(){return
pg_fetch_assoc($this->result);}function
fetch_row(){return
pg_fetch_row($this->result);}function
fetch_field(){$d=$this->offset++;$I=new
\stdClass;$I->orgtable=pg_field_table($this->result,$d);$I->name=pg_field_name($this->result,$d);$I->native_type=pg_field_type($this->result,$d);return$I;}}}elseif(extension_loaded("pdo_pgsql")){class
PgsqlDb
extends
PdoDb{var$extension="PDO_PgSQL";var$timeout=0;private$string,$username,$password,$database;function
attach(array$N,$V,#[\SensitiveParameter]
$E){$k=adminer()->database();$Sj=$N["port"];$rf=($N["host"]?:$N["socket"]);$this->string="pgsql:host='$rf'".($Sj?" port=$Sj":"")." client_encoding=utf8";$sm=adminer()->connectSsl();if(isset($sm["mode"]))$this->string
.=" sslmode=$sm[mode]";$this->username=$V;$this->password=$E;$this->database=($k!=""?$k:"postgres");return$this->dsn("$this->string dbname='".addcslashes($this->database,"'\\")."'",$V,$E);}function
select_db($wc){if($wc!=$this->database){$m=$this->dsn("$this->string dbname='".addcslashes($wc,"'\\")."'",$this->username,$this->password);if($m!=""){$this->error=$m;return
false;}$this->database=$wc;}return
true;}function
query($G,$Rn=false){$I=(self::$untrusted?$this->readOnlyQuery($G):parent::query($G,$Rn));if($this->timeout){$this->timeout=0;parent::query("RESET statement_timeout");}return$I;}private
function
readOnlyQuery($G){$this->error="";if(!$this->execute("BEGIN READ ONLY"))return
false;$I=$this->execute($G,[]);if($I)$this->store_result($I);$this->execute("COMMIT");return$I;}private
function
execute($G,$rj=null){return
adminer()->executeQuery($G,function()use($G,$rj){$H=($rj===null?$this->pdo->query($G):$this->pdo->prepare($G));if($H&&($rj===null||$H->execute($rj)))return$H;list(,$this->errno,$this->error)=($H?$H->errorInfo():$this->pdo->errorInfo());if(!$this->error)$this->error='Unknown error.';return
false;});}function
warnings(){}function
copyFrom($R,array$K){$I=adminer()->executeQuery("COPY $R FROM stdin",function()use($R,$K){return$this->pdo->pgsqlCopyFromArray($R,$K);});$this->error=idx($this->pdo->errorInfo(),2)?:'';return$I;}function
close(){}}}if(class_exists('Adminer\PgsqlDb')){class
Db
extends
PgsqlDb{function
multi_query($G){if(preg_match('~\bCOPY\s+(.+?)\s+FROM\s+stdin;\n?(.*)\n\\\\\.$~is',str_replace("\r\n","\n",$G),$A)){$K=explode("\n",$A[2]);$this->multi=false;$this->affected_rows=count($K);return$this->copyFrom($A[1],$K);}return
parent::multi_query($G);}}}class
Driver
extends
SqlDriver{static$extensions=["PgSQL","PDO_PgSQL"];static$jush="pgsql";static$serverSocket=true;var$functions=["char_length","lower","round","to_hex","to_timestamp","upper"];var$grouping=["avg","count","count distinct","max","min","sum"];var$nsOid="(SELECT oid FROM pg_namespace WHERE nspname = current_schema())";private$userTypes=[];function
operators($Km){return["=","<",">","<=",">=","!=","~","~*","!~","LIKE","LIKE %%","ILIKE","ILIKE %%","IN","BETWEEN","IS NULL","NOT LIKE","NOT ILIKE","NOT IN","IS NOT NULL","SQL"];}static
function
connect($N,$V,#[\SensitiveParameter]
$E){$g=parent::connect($N,$V,$E);if(is_string($g))return$g;$_o=get_val("SELECT version()",0,$g);$g->flavor=(preg_match('~CockroachDB~',$_o)?'cockroach':'');$g->server_info=preg_replace('~^\D*([\d.]+[-\w]*).*~','\1',$_o);if(min_version(9,0,$g))$g->query("SET application_name = 'Adminer'");if($g->flavor=='cockroach')add_driver(DRIVER,"CockroachDB");return$g;}function
__construct(Db$g){parent::__construct($g);$this->types=['Numbers'=>["smallint"=>5,"integer"=>10,"bigint"=>19,"boolean"=>1,"numeric"=>0,"real"=>7,"double precision"=>16,"money"=>20],'Date and time'=>["date"=>10,"time"=>8,"timestamp"=>19,"timestamptz"=>25,"interval"=>0],'Strings'=>["character"=>0,"character varying"=>0,"text"=>0,"tsquery"=>0,"tsvector"=>0,"uuid"=>0,"xml"=>0],'Binary'=>["bit"=>0,"bit varying"=>0,"bytea"=>0],'Network'=>["cidr"=>43,"inet"=>43,"macaddr"=>17,"macaddr8"=>23,"txid_snapshot"=>0],'Geometry'=>["box"=>0,"circle"=>0,"line"=>0,"lseg"=>0,"path"=>0,"point"=>0,"polygon"=>0],];if(min_version(9.2,0,$g)){$this->types['Strings']["json"]=4294967295;$this->types['Ranges']=["int4range"=>0,"int8range"=>0,"numrange"=>0,"daterange"=>0,"tsrange"=>0,"tstzrange"=>0];if(min_version(9.4,0,$g))$this->types['Strings']["jsonb"]=4294967295;}$this->insertFunctions=["char"=>"md5","date|time"=>"now",];$this->editFunctions=[number_type()=>"+/-","date|time"=>"+ interval/- interval","char|text"=>"||",];if(min_version(12,0,$g)){$this->generated[]="STORED";if(min_version(18,0,$g))$this->generated[]="VIRTUAL";}$this->partitionBy=["RANGE","LIST"];if(!$g->flavor)$this->partitionBy[]="HASH";}function
enumLength(array$n){$yi=$this->userTypes[$n["type"]];return($yi&&!preg_match('~]$~',$n["length"])?type_values($yi):"");}function
setUserTypes(array$Qn){$this->userTypes=array_flip($Qn);$this->types['User types']=array_fill_keys(array_keys($this->userTypes),0);}function
insertReturning($R){$La=array_filter(fields($R),function($n){return$n['auto_increment'];});return(count($La)==1?" RETURNING ".idf_escape(key($La)):"");}function
insertUpdate($R,array$K,array$fk){$e=array_keys(reset($K));$Tb=[];$co=[];foreach($e
as$x){if(isset($fk[idf_unescape($x)]))$Tb[]=$x;else$co[]="$x = EXCLUDED.$x";}if(!$Tb||!min_version(9.5)||count($Tb)!=count($fk))return
parent::insertUpdate($R,$K,$fk);$ak="INSERT INTO ".table($R)." (".implode(", ",$e).") VALUES\n";$Cm="\nON CONFLICT (".implode(", ",$Tb).")".($co?" DO UPDATE SET ".implode(", ",$co):" DO NOTHING");$xo=[];$y=0;foreach($K
as$O){$Y="(".implode(", ",$O).")";if($xo&&strlen($ak)+$y+strlen($Y)+strlen($Cm)>1e6){if(!queries($ak.implode(",\n",$xo).$Cm))return
false;$xo=[];$y=0;}$xo[]=$Y;$y+=strlen($Y)+2;}return
queries($ak.implode(",\n",$xo).$Cm);}function
slowQuery($G,$nn){$this->conn->query("SET statement_timeout = ".(1000*$nn));$this->conn->timeout=1000*$nn;return$G;}function
convertSearch($u,array$X,array$n){$Jj=preg_match('(LIKE|^!?~)',$X["op"]);$Vh=preg_match('~^(character( varying)?|text|citext|bpchar|name)$~',$n["type"])||(!$Jj&&preg_match('~'.number_type().'|^(date|time|timetz|timestamp|timestamptz|boolean|uuid|inet|cidr|macaddr8?)$~',$n["type"]));return($Vh&&!preg_match('~\[]$~',$n["full_type"])?$u:"CAST($u AS text)");}function
quoteBinary($jl){return"decode('".bin2hex($jl)."', 'hex')";}function
md5($d,array$n){if(is_blob($n)||preg_match('~'.text_type().'~',$n["type"]))return"MD5($d)";}function
warnings(){return$this->conn->warnings();}function
errorLine($G){return(preg_match('~^LINE (\d+):~m',$this->conn->error,$A)?(int)$A[1]:0);}function
tableHelp($B,$jg=false){$Rg=["information_schema"=>"infoschema","pg_catalog"=>($jg?"view":"catalog"),];$_=$Rg[$_GET["ns"]];if($_)return"$_-".str_replace("_","-",$B).".html";}function
inheritsFrom($R){return
get_rows("SELECT relname AS table, nspname AS ns FROM pg_class JOIN pg_inherits ON inhparent = oid JOIN pg_namespace ON relnamespace = pg_namespace.oid WHERE inhrelid = ".$this->tableOid($R)." ORDER BY 2, 1");}function
inheritedTables($R){return
get_rows("SELECT relname AS table, nspname AS ns FROM pg_inherits JOIN pg_class ON inhrelid = oid JOIN pg_namespace ON relnamespace = pg_namespace.oid WHERE inhparent = ".$this->tableOid($R)." ORDER BY 2, 1");}function
partitionsInfo($R){$J=(min_version(10)?$this->conn->query("SELECT * FROM pg_partitioned_table WHERE partrelid = ".$this->tableOid($R))->fetch_assoc():null);if($J){$c=get_vals("SELECT attname FROM pg_attribute WHERE attrelid = $J[partrelid] AND attnum IN (".str_replace(" ",", ",$J["partattrs"]).")");$db=['h'=>'HASH','l'=>'LIST','r'=>'RANGE'];return["partition_by"=>$db[$J["partstrat"]],"partition"=>implode(", ",array_map('Adminer\idf_escape',$c)),];}return[];}function
routineTriggers($B){return
get_rows("SELECT nspname AS ns, relname AS table, tgname AS trigger
FROM pg_trigger
JOIN pg_class ON tgrelid = pg_class.oid
JOIN pg_namespace ON relnamespace = pg_namespace.oid
WHERE NOT tgisinternal AND tgfoid = substring(".q($B).", '[0-9]+\$')::oid
ORDER BY 1, 2, 3");}function
tableOid($R){return"(SELECT oid FROM pg_class WHERE relnamespace = $this->nsOid AND relname = ".q($R)." AND relkind IN ('r', 'm', 'v', 'f', 'p'))";}function
allFields(){$I=[];$K=get_rows("SELECT c.relname AS tab, a.attname AS field, a.attnotnull::int,
	format_type(a.atttypid, a.atttypmod) AS full_type, i.indrelid AS primary
FROM pg_class c
JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
LEFT JOIN pg_index i ON i.indrelid = c.oid AND i.indisprimary AND a.attnum = ANY(i.indkey)
WHERE c.relnamespace = $this->nsOid
AND c.relkind IN ('r', 'm', 'v', 'f', 'p')".(min_version(10)?"
AND c.relispartition IS NOT TRUE":"")."
ORDER BY c.relname, a.attnum",$this->conn);foreach($K
as$J){parse_full_type($J);$J["null"]=!$J["attnotnull"];$I[$J["tab"]][]=$J;}return$I;}function
indexAlgorithms(array$Km){static$I=[];if(!$I)$I=get_vals("SELECT amname FROM pg_am".(min_version(9.6)?" WHERE amtype = 'i'":"")." ORDER BY amname = '".($this->conn->flavor=='cockroach'?"prefix":"btree")."' DESC, amname");return$I;}function
indexOpclasses(){static$I=[];if(!$I&&$this->conn->flavor!='cockroach')$I=get_vals("SELECT DISTINCT opcname FROM pg_catalog.pg_opclass WHERE NOT opcdefault ORDER BY opcname");return$I;}function
supportsIndex(array$S){return$S["Engine"]!="view";}function
hasCStyleEscapes(){static$fb;if($fb===null)$fb=(get_val("SHOW standard_conforming_strings",0,$this->conn)=="off");return$fb;}function
hasEstimatedRows(){return
true;}function
isSystem($k,$L=""){return($L!=""?information_schema($k,$L)||preg_match('~^pg_~',$L):in_array($k,["postgres","template1"])||($this->conn->flavor=='cockroach'&&$k=="system"));}}function
idf_escape($u){return'"'.str_replace('"','""',$u).'"';}function
table($u){return($_POST["schema_style"]===""&&$_GET["ns"]!=""?idf_escape($_GET["ns"]).".":"").idf_escape($u);}function
get_databases($se){return
get_vals("SELECT datname FROM pg_database
WHERE datallowconn = TRUE AND has_database_privilege(datname, 'CONNECT')
ORDER BY datname");}function
limit($G,$Z,$z,$xi=0,$Cl=" "){return" $G$Z".($z?$Cl."LIMIT $z".($xi?" OFFSET $xi":""):"");}function
limit1($R,$G,$Z,$Cl="\n"){return(preg_match('~^INTO~',$G)?limit($G,$Z,1,0,$Cl):" $G".(is_view(table_status1($R))?$Z:$Cl."WHERE (tableoid, ctid) = (SELECT tableoid, ctid FROM ".table($R).$Z.$Cl."LIMIT 1)"));}function
db_collation($k,array$Ib){static$I;if($I===null)$I=get_key_vals("SELECT datname, datcollate FROM pg_database");return$I[$k];}function
logged_user(){return
get_val("SELECT user");}function
tables_list(){$G="SELECT table_name, table_type FROM information_schema.tables WHERE table_schema = current_schema()";if(support("materializedview"))$G
.="
UNION ALL
SELECT matviewname, 'MATERIALIZED VIEW'
FROM pg_matviews
WHERE schemaname = current_schema()";$G
.="
ORDER BY 1";return
get_key_vals($G);}function
count_tables(array$j){$I=[];foreach($j
as$k){if(connection()->select_db($k))$I[$k]=count(tables_list());}return$I;}function
table_status($B="",$Yd=false){static$df;if($df===null)$df=get_val("SELECT 'pg_table_size'::regproc");$Gl=(!$Yd&&min_version(10));$I=[];foreach(get_rows("SELECT
	relname AS \"Name\",
	CASE relkind WHEN 'v' THEN 'view' WHEN 'm' THEN 'materialized view' ELSE 'table' END AS \"Engine\"".($df?",
	pg_table_size(c.oid) AS \"Data_length\",
	pg_indexes_size(c.oid) AS \"Index_length\"":"").",
	obj_description(c.oid, 'pg_class') AS \"Comment\",
	".(min_version(12)?"''":"CASE WHEN relhasoids THEN 'oid' ELSE '' END")." AS \"Oid\",
	reltuples AS \"Rows\",
	EXISTS (SELECT 1 FROM pg_index WHERE indrelid = c.oid AND NOT indisvalid)::int AS invalid_index,
	".($Gl?"seq.last_value":"NULL")." AS \"Auto_increment\"".(min_version(10)?",
	relispartition::int AS dependent,
	CASE WHEN relispartition THEN (SELECT p.relname FROM pg_inherits JOIN pg_class p ON p.oid = inhparent WHERE inhrelid = c.oid) END AS partition_of":"")."
FROM pg_class c
".($Gl?"LEFT JOIN (
	SELECT d.refobjid, max(s.last_value) AS last_value
	FROM pg_depend d
	JOIN pg_class sc ON sc.oid = d.objid AND sc.relkind = 'S' AND sc.relnamespace = ".driver()->nsOid."
	JOIN pg_sequences s ON s.schemaname = current_schema() AND s.sequencename = sc.relname
	WHERE d.classid = 'pg_class'::regclass AND d.refclassid = 'pg_class'::regclass AND d.deptype IN ('a', 'i')
	".($B!=""?"AND d.refobjid = ".driver()->tableOid($B):"")."
	GROUP BY d.refobjid
) seq ON seq.refobjid = c.oid
":"")."WHERE relkind IN ('r', 'm', 'v', 'f', 'p')
AND relnamespace = ".driver()->nsOid."
".($B!=""?"AND relname = ".q($B):"ORDER BY relname"))as$J)$I[$J["Name"]]=$J;return$I;}function
is_view(array$S){return
in_array($S["Engine"],["view","materialized view"]);}function
fk_support(array$S){return
true;}function
parse_full_type(array&$J){static$va=['timestamp without time zone'=>'timestamp','timestamp with time zone'=>'timestamptz','time without time zone'=>'time','time with time zone'=>'timetz',];preg_match('~([^([]+)(\((.*)\))?([a-z ]+)?((\[[0-9]*])*)$~',$J["full_type"],$A);list(,$U,$y,$J["length"],$ma,$Ea)=$A;$J["length"].=$Ea;$ub=$U.$ma;if(isset($va[$ub])){$J["type"]=$va[$ub];$J["full_type"]=$J["type"].$y.$Ea;}else{$Sn=idf_unescape($U);$J["type"]=(is_user_type($Sn)?$Sn:$U);$J["full_type"]=$J["type"].$y.$ma.$Ea;}}function
fields($R){$I=[];foreach(get_rows("SELECT
	a.attname AS field,
	format_type(a.atttypid, a.atttypmod) AS full_type,
	pg_get_expr(d.adbin, d.adrelid) AS default,
	a.attnotnull::int,
	i.indrelid AS primary,
	t.typcategory,
	col_description(a.attrelid, a.attnum) AS comment".(min_version(10)?",
	a.attidentity".(min_version(12)?",
	a.attgenerated":""):"")."
FROM pg_attribute a
JOIN pg_type t ON t.oid = a.atttypid
LEFT JOIN pg_attrdef d ON a.attrelid = d.adrelid AND a.attnum = d.adnum
LEFT JOIN pg_index i ON a.attrelid = i.indrelid AND a.attnum = ANY(i.indkey) AND i.indisprimary
WHERE a.attrelid = ".driver()->tableOid($R)."
AND NOT a.attisdropped
AND a.attnum > 0
ORDER BY a.attnum")as$J){parse_full_type($J);$J["default_sql"]=($J["default"]!==null&&!$J["attidentity"]&&!$J["attgenerated"]&&!preg_match("~^(('(?:[^']|'')*'|NULL)(::[^,)]+)?|[-+]?[\\d.]+|true|false)$~s",$J["default"]));if(in_array($J['attidentity'],['a','d']))$J['default']='GENERATED '.($J['attidentity']=='d'?'BY DEFAULT':'ALWAYS').' AS IDENTITY';$J["generated"]=idx(["s"=>"STORED","v"=>"VIRTUAL"],$J["attgenerated"],"");$J["composite"]=($J["typcategory"]=="C");$J["null"]=!$J["attnotnull"];$J["auto_increment"]=$J['attidentity']||preg_match('~^nextval\(~i',$J["default"])||preg_match('~^unique_rowid\(~',$J["default"]);$J["privileges"]=["insert"=>1,"select"=>1,"update"=>1,"where"=>1,"order"=>1];if(!$J['generated']&&preg_match('~(.+)::[^,)]+(.*)~',$J["default"],$A)&&($A[2]!=""||preg_match("~^('.*'|NULL)\$~s",$A[1])))$J["default"]=($A[1]=="NULL"?null:idf_unescape($A[1]).$A[2]);$I[$J["field"]]=$J;}return$I;}function
indexes($R,$h=null){$h=connection($h);$I=[];$Rm=driver()->tableOid($R);$e=get_key_vals("SELECT attnum, attname FROM pg_attribute WHERE attrelid = $Rm AND attnum > 0",$h);foreach(get_rows("SELECT relname, indisunique::int, indisprimary::int, indisvalid::int, indkey, indoption, amname,
	pg_get_expr(indpred, indrelid, true) AS partial, pg_get_expr(indexprs, indrelid) AS indexpr".($h->flavor=='cockroach'?"":",
	(SELECT string_agg(CASE WHEN opcdefault THEN '' ELSE opcname END, ' ' ORDER BY s)
		FROM generate_subscripts(indclass, 1) AS s JOIN pg_catalog.pg_opclass ON pg_opclass.oid = indclass[s]) AS opclasses")."
FROM pg_index
JOIN pg_class ON indexrelid = oid
JOIN pg_am ON pg_am.oid = pg_class.relam
WHERE indrelid = $Rm
ORDER BY indisprimary DESC, indisunique DESC",$h)as$J){$Lk=$J["relname"];$I[$Lk]["type"]=($J["indisprimary"]?"PRIMARY":($J["indisunique"]?"UNIQUE":"INDEX"));$I[$Lk]["columns"]=[];$I[$Lk]["descs"]=[];$I[$Lk]["algorithm"]=$J["amname"];$I[$Lk]["partial"]=$J["partial"];$I[$Lk]["invalid"]=!$J["indisvalid"];$Lf=preg_split('~(?<=\)), (?=\()~',$J["indexpr"]);foreach(explode(" ",$J["indkey"])as$Mf)$I[$Lk]["columns"][]=($Mf?$e[$Mf]:array_shift($Lf));foreach(explode(" ",$J["indoption"])as$Nf)$I[$Lk]["descs"][]=(intval($Nf)&1?'1':null);$I[$Lk]["opclasses"]=($J["opclasses"]!=""?explode(" ",$J["opclasses"]):[]);$I[$Lk]["lengths"]=[];}return$I;}function
foreign_keys($R){$I=[];foreach(get_rows("SELECT conname, condeferrable::int AS deferrable, condeferred::int AS deferred, pg_get_constraintdef(oid) AS definition
FROM pg_constraint
WHERE conrelid = ".driver()->tableOid($R)."
AND contype = 'f'::char
ORDER BY conkey, conname")as$J){$J['deferrable']=($J['deferrable']?'':'NOT ').'DEFERRABLE'.($J['deferred']?' INITIALLY DEFERRED':'');if(preg_match('~FOREIGN KEY\s*\((.+)\)\s*REFERENCES (.+)\((.+)\)(.*)$~iA',$J['definition'],$A)){$J['source']=array_map('Adminer\idf_unescape',array_map('trim',explode(',',$A[1])));if(preg_match('~^(("([^"]|"")+"|[^"]+)\.)?"?("([^"]|"")+"|[^"]+)$~',$A[2],$ah)){$J['ns']=idf_unescape($ah[2]);$J['table']=idf_unescape($ah[4]);}$J['target']=array_map('Adminer\idf_unescape',array_map('trim',explode(',',$A[3])));$J['on_delete']=(preg_match("~ON DELETE (".driver()->onActions.")~",$A[4],$ah)?$ah[1]:'NO ACTION');$J['on_update']=(preg_match("~ON UPDATE (".driver()->onActions.")~",$A[4],$ah)?$ah[1]:'NO ACTION');$I[$J['conname']]=$J;}}return$I;}function
view($B){return["select"=>trim(get_val("SELECT pg_get_viewdef(".driver()->tableOid($B).")"))];}function
collations(){return(isset($_GET["database"])&&DB==""&&connection()->flavor!='cockroach'&&min_version(13)?get_vals("SELECT DISTINCT collcollate FROM pg_collation WHERE collprovider = 'c' ORDER BY 1"):[]);}function
information_schema($k,$L=""){$Im=["information_schema","pg_catalog","pg_toast"];if(connection()->flavor=='cockroach'){$Im[]="crdb_internal";$Im[]="pg_extension";}return
in_array($L!=""?$L:get_schema(),$Im);}function
error(){$I=h(connection()->error);if(preg_match('~^(.*\n)?([^\n]*)\n( *)\^(\n.*)?$~s',$I,$A))$I=$A[1].preg_replace('~((?:[^&]|&[^;]*;){'.strlen($A[3]).'})(.*)~','\1<b>\2</b>',$A[2]).$A[4];return
nl_br($I);}function
create_database($k,$Hb){return
queries("CREATE DATABASE ".idf_escape($k).($Hb?" TEMPLATE template0 LOCALE ".q($Hb):""));}function
drop_databases(array$j){connection()->close();return
apply_queries("DROP DATABASE",$j,'Adminer\idf_escape');}function
rename_database($B,$Hb){connection()->close();return!!queries("ALTER DATABASE ".idf_escape(DB)." RENAME TO ".idf_escape($B));}function
auto_increment(){return"";}function
alter_table($R,$B,array$o,array$ue,$f,$xd,$Hb,$La,$Aj){$b=[];$sk=[];if($R!=""&&$R!=$B)$sk[]="ALTER TABLE ".table($R)." RENAME TO ".table($B);$Dl="";$cj=($R!=""?fields($R):[]);foreach($o
as$n){$d=idf_escape($n[0]);$X=$n[1];if(!$X)$b[]="DROP $d";else{$bj=$cj[$n[0]];$Zi=($bj?process_field($bj,$bj):[]);$uo=$X[5];unset($X[5]);if($n[0]==""){if(isset($X[6]))$X[1]=($X[1]==" bigint"?" big":($X[1]==" smallint"?" small":" "))."serial";$b[]=($R!=""?"ADD ":"  ").implode($X);if(isset($X[6]))$b[]=($R!=""?"ADD":" ")." PRIMARY KEY ($X[0])";}else{if($d!=$X[0])$sk[]="ALTER TABLE ".table($B)." RENAME $d TO $X[0]";if($X[1]!=$Zi[1])$b[]="ALTER $d TYPE$X[1]";if($X[3]!=$Zi[3]||isset($X[6])!=isset($Zi[6])){$El=$R."_".idf_unescape($X[0])."_seq";$b[]="ALTER $d ".($X[3]?"SET".preg_replace('~GENERATED ALWAYS(.*) (STORED|VIRTUAL)~','EXPRESSION\1',$X[3]):(isset($X[6])?"SET DEFAULT nextval(".q($El).")":"DROP DEFAULT"));if(isset($X[6]))$Dl="CREATE SEQUENCE IF NOT EXISTS ".idf_escape($El)." OWNED BY ".idf_escape($R).".$X[0]";}if($X[2]!=$Zi[2])$b[]="ALTER $d ".($X[2]==" NULL"?"DROP NOT":"SET").$X[2];}if($uo!=$Zi[5])$sk[]="COMMENT ON COLUMN ".table($B).".$X[0] IS ".($uo!=""?substr($uo,9):"''");}}if($R==""){$b=array_merge($b,$ue);$P="";if($Aj){$Db=(connection()->flavor=='cockroach');$P=" PARTITION BY $Aj[partition_by]($Aj[partition])";if($Aj["partition_by"]=='HASH'){$Bj=+$Aj["partitions"];for($s=0;$s<$Bj;$s++)$sk[]="CREATE TABLE ".idf_escape($B."_$s")." PARTITION OF ".idf_escape($B)." FOR VALUES WITH (MODULUS $Bj, REMAINDER $s)";}else{$ck="MINVALUE";foreach($Aj["partition_names"]as$s=>$X){$Y=$Aj["partition_values"][$s];$wj=" VALUES ".($Aj["partition_by"]=='LIST'?"IN ($Y)":"FROM ($ck) TO ($Y)");if($Db)$P
.=($s?",":" (")."\n  PARTITION ".(preg_match('~^DEFAULT$~i',$X)?$X:idf_escape($X))."$wj";else$sk[]="CREATE TABLE ".idf_escape($B."_$X")." PARTITION OF ".idf_escape($B)." FOR$wj";$ck=$Y;}$P
.=($Db?"\n)":"");}}array_unshift($sk,"CREATE TABLE ".table($B)." (\n".implode(",\n",$b)."\n)$P");}else{if($b)array_unshift($sk,"ALTER TABLE ".table($R)."\n".implode(",\n",$b));if($ue)$sk[]="ALTER TABLE ".table($B)."\n".implode(",\n",$ue);}if($Dl)array_unshift($sk,$Dl);if($f!==null)$sk[]="COMMENT ON TABLE ".table($B)." IS ".q($f);foreach($sk
as$G){if(!queries($G))return
false;}if($La!=""){foreach(fields($B)as$ce=>$n){if($n["auto_increment"])return!!queries("SELECT setval(pg_get_serial_sequence(".q(table($B)).", ".q($ce)."), $La)");}}return
true;}function
alter_indexes($R,$b){$i=[];$ed=[];$sk=[];$Rb=(support("concurrent_indexes")&&$_POST["concurrently"]?" CONCURRENTLY":"");foreach($b
as$X){if($X[0]=="UNIQUE"&&$X[2]=="DROP"&&!get_val("SELECT 1 FROM pg_constraint JOIN pg_class ON conindid = pg_class.oid WHERE conrelid = ".driver()->tableOid($R)." AND relname = ".q($X[1])))$X[0]="INDEX";if($X[0]!="INDEX")$i[]=($X[2]=="DROP"?"\nDROP CONSTRAINT ".idf_escape($X[1]):"\nADD".($X[1]!=""?" CONSTRAINT ".idf_escape($X[1]):"")." $X[0] ".($X[0]=="PRIMARY"?"KEY ":"")."(".implode(", ",$X[2]).")");elseif($X[2]=="DROP")$ed[]=idf_escape($X[1]);else$sk[]="CREATE INDEX$Rb ".idf_escape($X[1]!=""?$X[1]:uniqid($R."_"))." ON ".table($R).($X[3]?" USING $X[3]":"")." (".implode(", ",$X[2]).")".($X[4]?" WHERE $X[4]":"");}if($i)array_unshift($sk,"ALTER TABLE ".table($R).implode(",",$i));if($ed){$sk=array_merge(($Rb?array_map(function($u){return"DROP INDEX CONCURRENTLY $u";},$ed):["DROP INDEX ".implode(", ",$ed)]),$sk);}foreach($sk
as$G){if(!queries($G))return
false;}return
true;}function
truncate_tables(array$T){return!!queries("TRUNCATE ".implode(", ",array_map('Adminer\table',$T)));}function
drop_kinds(array$T){$I=["MATERIALIZED VIEW"=>[],"VIEW"=>[],"TABLE"=>[]];foreach($T
as$B=>$S)$I[strtoupper($S["Engine"])][]=table($B);return
array_filter($I);}function
drop_views(array$Bo){return
drop_tables($Bo);}function
drop_tables(array$T){$xm=[];foreach($T
as$R)$xm[$R]=table_status1($R);foreach(drop_kinds($xm)as$ug=>$Uh){if(!queries("DROP $ug ".implode(", ",$Uh)))return
false;}return
true;}function
move_tables(array$T,array$Bo,$cn){foreach(array_merge($T,$Bo)as$R){$P=table_status1($R);if(!queries("ALTER ".strtoupper($P["Engine"])." ".table($R)." SET SCHEMA ".idf_escape($cn)))return
false;}return
true;}function
trigger($B,$R){if($B=="")return["Statement"=>"EXECUTE PROCEDURE ()"];$e=[];$Z="WHERE trigger_schema = current_schema() AND event_object_table = ".q($R)." AND trigger_name = ".q($B);foreach(get_rows("SELECT * FROM information_schema.triggered_update_columns $Z")as$J)$e[]=$J["event_object_column"];$I=[];foreach(get_rows('SELECT trigger_name AS "Trigger", action_timing AS "Timing", event_manipulation AS "Event", \'FOR EACH \' || action_orientation AS "Type", action_statement AS "Statement"
FROM information_schema.triggers'."
$Z
ORDER BY event_manipulation DESC")as$J){if($e&&$J["Event"]=="UPDATE")$J["Event"].=" OF";$J["Of"]=implode(", ",$e);if($I)$J["Event"].=" OR $I[Event]";$I=$J;}return$I;}function
triggers($R){$I=[];$Ie=[];foreach(get_rows('SELECT t.tgname, r.routine_schema AS ns, r.specific_name AS function, r.routine_name AS name
FROM pg_catalog.pg_trigger t
JOIN information_schema.routines r ON substring(r.specific_name, \'[0-9]+$\')::oid = t.tgfoid
WHERE NOT t.tgisinternal AND t.tgrelid = (
	SELECT c.oid FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = current_schema() AND c.relname = '.q($R).'
)')as$J)$Ie[array_shift($J)]=$J;foreach(get_rows("SELECT * FROM information_schema.triggers WHERE trigger_schema = current_schema() AND event_object_table = ".q($R))as$J){$Fn=trigger($J["trigger_name"],$R);$I[$Fn["Trigger"]]=[$Fn["Timing"],$Fn["Event"]];if($Ie[$Fn["Trigger"]])$I[$Fn["Trigger"]][]=$Ie[$Fn["Trigger"]];}return$I;}function
trigger_options(){return["Timing"=>["BEFORE","AFTER"],"Event"=>["INSERT","UPDATE","UPDATE OF","DELETE","INSERT OR UPDATE","INSERT OR UPDATE OF","DELETE OR INSERT","DELETE OR UPDATE","DELETE OR UPDATE OF","DELETE OR INSERT OR UPDATE","DELETE OR INSERT OR UPDATE OF",],"Type"=>["FOR EACH ROW","FOR EACH STATEMENT"],];}function
routine($B,$U){$Ri=routine_options($U);$_l=array_intersect_key(["VOLATILITY"=>"CASE p.provolatile WHEN 'i' THEN 'IMMUTABLE' WHEN 's' THEN 'STABLE' ELSE 'VOLATILE' END","NULL_INPUT"=>"CASE WHEN p.proisstrict THEN 'RETURNS NULL ON NULL INPUT' ELSE 'CALLED ON NULL INPUT' END","SECURITY"=>"CASE WHEN p.prosecdef THEN 'SECURITY DEFINER' ELSE 'SECURITY INVOKER' END","PARALLEL"=>"CASE p.proparallel WHEN 's' THEN 'PARALLEL SAFE' WHEN 'r' THEN 'PARALLEL RESTRICTED' ELSE 'PARALLEL UNSAFE' END",],$Ri);foreach($_l
as$x=>$M)$_l[$x]="$M AS \"$x\"";$K=get_rows('SELECT r.routine_definition AS definition, LOWER(r.external_language) AS language, '.($_l?implode(', ',$_l).', ':'').'r.*
FROM information_schema.routines r
LEFT JOIN pg_catalog.pg_proc p ON p.oid::text = substring(r.specific_name, \'[0-9]+$\')
WHERE r.routine_schema = current_schema() AND r.specific_name = '.q($B));if(!$K)return[];$I=$K[0];$I["definition"]=trim("$I[definition]","\r\n");$I["options"]=array_intersect_key($I,$Ri);$I["returns"]=["type"=>preg_replace('~^_(.*)~','\1[]',"$I[type_udt_name]")];$I["fields"]=get_rows("SELECT COALESCE(parameter_name, ordinal_position::text) AS field,
	CASE data_type WHEN 'USER-DEFINED' THEN udt_name WHEN 'ARRAY' THEN substr(udt_name, 2) || '[]' ELSE data_type END AS type,
	character_maximum_length AS length, parameter_mode AS inout, parameter_default AS \"default\", TRUE AS \"null\"
FROM information_schema.parameters
WHERE specific_schema = current_schema() AND specific_name = ".q($B)."
ORDER BY ordinal_position");return$I;}function
routines(){return
get_rows('SELECT specific_name AS "SPECIFIC_NAME", routine_type AS "ROUTINE_TYPE", routine_name AS "ROUTINE_NAME", type_udt_name AS "DTD_IDENTIFIER"
FROM information_schema.routines
WHERE routine_schema = current_schema()'.(connection()->flavor=='cockroach'?'':"
AND substring(specific_name, '[0-9]+\$')::oid NOT IN (SELECT objid FROM pg_catalog.pg_depend WHERE classid = 'pg_proc'::regclass AND deptype = 'e')").'
ORDER BY SPECIFIC_NAME');}function
routine_languages(){$I=[];foreach(get_vals("SELECT LOWER(lanname) FROM pg_catalog.pg_language")as$Cg)$I[$Cg]=(preg_match('~sql$~',$Cg)?"pgsql":"txt");return$I;}function
routine_options($al){$Db=(connection()->flavor=='cockroach');$vl=($Db?[]:["SECURITY"=>["SECURITY INVOKER","SECURITY DEFINER"]]);if($al=="PROCEDURE")return$vl;return["VOLATILITY"=>["VOLATILE","STABLE","IMMUTABLE"],"NULL_INPUT"=>["CALLED ON NULL INPUT","RETURNS NULL ON NULL INPUT"],]+$vl+($Db?[]:["PARALLEL"=>["PARALLEL UNSAFE","PARALLEL RESTRICTED","PARALLEL SAFE"],]);}function
routine_id($B,array$J){$I=[];foreach($J["fields"]as$n){$y=$n["length"];$I[]=$n["type"].($y?"($y)":"");}return
idf_escape($B)."(".implode(", ",$I).")";}function
last_id($H){$J=(is_object($H)?$H->fetch_row():[]);return($J?$J[0]:0);}function
explain(Db$g,$G){return$g->query("EXPLAIN $G");}function
found_rows(array$S,array$Z){if(preg_match("~ rows=([0-9]+)~",get_val("EXPLAIN SELECT * FROM ".idf_escape($S["Name"]).($Z?" WHERE ".implode(" AND ",$Z):"")),$Kk))return$Kk[1];}function
types($Ud=false){$Db=connection()->flavor=='cockroach';$vg=($Db?"'e'":"'b','c','d','e'".(min_version(9.2)?",'r'":""));return
get_key_vals("SELECT t.oid, t.typname
FROM pg_type t
WHERE t.typnamespace = ".driver()->nsOid."
AND t.typtype IN ($vg)".($Db?"
AND t.typelem = 0":"
AND (t.typrelid = 0 OR (SELECT c.relkind FROM pg_class c WHERE c.oid = t.typrelid) = 'c')"."
AND NOT EXISTS (SELECT 1 FROM pg_type e WHERE e.typarray = t.oid)".($Ud?'':"
AND t.oid NOT IN (SELECT objid FROM pg_catalog.pg_depend WHERE classid = 'pg_type'::regclass AND deptype = 'e')"))."
ORDER BY t.typname");}function
type_values($t){$Ad=get_vals("SELECT enumlabel FROM pg_enum WHERE enumtypid = $t ORDER BY enumsortorder");return($Ad?"'".implode("', '",array_map('addslashes',$Ad))."'":"");}function
collation_name($yi){return(min_version(9.1)?"(SELECT collname FROM pg_collation WHERE oid = $yi AND collname != 'default')":"NULL");}function
type_definition($t){$U=first(get_rows("SELECT typtype, typisdefined::int AS defined, typrelid FROM pg_type WHERE oid = $t"));$I=["kind"=>($U?$U["typtype"]:""),"definition"=>""];if(!$U||!$U["defined"])return$I;switch($I["kind"]){case'e':$xo=get_vals("SELECT enumlabel FROM pg_enum WHERE enumtypid = $t ORDER BY enumsortorder");$I["definition"]="AS ENUM (".implode(", ",array_map('Adminer\q',$xo)).")";break;case'c':$e=[];foreach(get_rows("SELECT attname, format_type(atttypid, atttypmod) AS full_type, ".collation_name("attcollation")." AS collation
FROM pg_attribute
WHERE attrelid = $U[typrelid] AND attnum > 0 AND NOT attisdropped
ORDER BY attnum")as$J)$e[]=idf_escape($J["attname"])." $J[full_type]".($J["collation"]?" COLLATE ".idf_escape($J["collation"]):"");$I["definition"]="AS (\n\t".implode(",\n\t",$e)."\n)";break;case'd':$bd=first(get_rows("SELECT format_type(typbasetype, typtypmod) AS base, typnotnull::int AS notnull, typdefault, ".collation_name("typcollation")." AS collation
FROM pg_type WHERE oid = $t"));$I["definition"]="AS $bd[base]".($bd["collation"]?" COLLATE ".idf_escape($bd["collation"]):"").($bd["typdefault"]!=""?" DEFAULT $bd[typdefault]":"").($bd["notnull"]?" NOT NULL":"");foreach(get_rows("SELECT conname, pg_get_constraintdef(oid) AS definition FROM pg_constraint WHERE contypid = $t AND contype != 'n' ORDER BY conname")as$J)$I["definition"].=" CONSTRAINT ".idf_escape($J["conname"])." $J[definition]";break;case'r':$_k=first(get_rows("SELECT format_type(rngsubtype, NULL) AS subtype,
(SELECT opcname FROM pg_opclass WHERE oid = rngsubopc) AS subtype_opclass,
".collation_name("rngcollation")." AS collation,
NULLIF(rngcanonical, 0)::regproc::text AS canonical,
NULLIF(rngsubdiff, 0)::regproc::text AS subtype_diff".(min_version(14)?",
(SELECT typname FROM pg_type WHERE oid = rngmultitypid) AS multirange_type_name":"")."
FROM pg_range WHERE rngtypid = $t"));$Ri=[];foreach(["subtype"=>0,"subtype_opclass"=>1,"collation"=>1,"canonical"=>0,"subtype_diff"=>0,"multirange_type_name"=>1]as$x=>$Gd){if($_k[$x]!="")$Ri[]=strtoupper($x)." = ".($Gd?idf_escape($_k[$x]):$_k[$x]);}$I["definition"]="AS RANGE (".implode(", ",$Ri).")";}return$I;}function
schemas(){return
get_vals("SELECT nspname FROM pg_namespace ORDER BY nspname");}function
get_schema(){if($_GET["ns"]!="")return$_GET["ns"];return(string)get_val("SELECT current_schema()");}function
set_schema($L,$h=null){$_GET["ns"]=$L;$I=get_val("SELECT set_config('search_path', ".q(idf_escape($L)).", false) FROM pg_namespace WHERE nspname = ".q($L),0,$h);driver()->setUserTypes(types(true));return!!$I;}function
schema_comment($L){return(string)get_val("SELECT obj_description(oid, 'pg_namespace') FROM pg_namespace WHERE nspname = ".q($L));}function
set_schema_comment($L,$f){return!!queries("COMMENT ON SCHEMA ".idf_escape($L)." IS ".q($f));}function
drop_sql(array$T){$I="";foreach(drop_kinds($T)as$ug=>$Uh)$I
.="DROP $ug IF EXISTS ".implode(", ",$Uh).";\n";return($I?"$I\n":"");}function
foreign_keys_sql($R){$I="";$pe=foreign_keys($R);ksort($pe);$Cb=(min_version(11)?array_flip(get_vals("SELECT conname FROM pg_constraint WHERE conrelid = ".driver()->tableOid($R)." AND contype = 'f' AND conparentid != 0")):[]);$Ii=(driver()->partitionsInfo($R)?"":"ONLY ");foreach(array_diff_key($pe,$Cb)as$oe=>$ne){$I
.="ALTER TABLE $Ii".table($R)." ADD CONSTRAINT ".idf_escape($oe)." ".preg_replace_callback('~( REFERENCES )([^(.]+)\(~',function(array$A){return$A[1].table(idf_unescape($A[2]))."(";},$ne["definition"]).";\n";}return($I?"$I\n":$I);}function
indexes_sql($R,$fk=""){$I="";$G="SELECT indexdef, quote_ident(schemaname) || '.' || quote_ident(tablename) AS qualified, quote_ident(current_database()) AS db
FROM pg_catalog.pg_indexes
WHERE schemaname = current_schema() AND tablename = ".q($R).($fk!=""?" AND indexname != ".q($fk):"").(min_version(11)?"
AND NOT EXISTS (SELECT 1 FROM pg_inherits WHERE inhrelid = (quote_ident(schemaname) || '.' || quote_ident(indexname))::regclass)":"");foreach(get_rows($G,null,"-- ")as$J)$I
.="\n\n".str_replace([" $J[db].$J[qualified] USING "," $J[qualified] USING "]," ".table($R)." USING ",$J["indexdef"]).";";return$I;}function
create_sql($R,$La,$Am){$Vk=[];$Gl=[];$Hl=[];$Fl=[];$P=table_status1($R);if(is_view($P)){$Ao=view($R);$i="CREATE ".strtoupper($P["Engine"])." ".table($R)." AS ".rtrim($Ao["select"],";").";";return
rtrim($i.indexes_sql($R),';');}$o=fields($R);if(count($P)<2||empty($o))return"";$Pb=($P['Comment']?"\n\nCOMMENT ON TABLE ".table($P['Name'])." IS ".q($P['Comment']).";":"");foreach($o
as$ce=>$n){if($n['comment'])$Pb
.="\n\nCOMMENT ON COLUMN ".table($P['Name']).".".idf_escape($ce)." IS ".q($n['comment']).";";}$wj=driver()->partitionsInfo($P['Name']);$yj=($wj?"\nPARTITION BY $wj[partition_by]($wj[partition])":"");if($P['partition_of']!=""){$Rm=driver()->tableOid($R);$wb=get_vals("SELECT 'CONSTRAINT ' || quote_ident(conname) || ' ' || pg_get_constraintdef(oid)
FROM pg_constraint
WHERE conrelid = $Rm AND contype = 'c' AND conislocal
ORDER BY conname");$I="CREATE TABLE ".table($P['Name'])." PARTITION OF ".table($P['partition_of']).($wb?" (\n    ".implode(",\n    ",$wb)."\n)":"")." ".get_val("SELECT pg_get_expr(relpartbound, oid) FROM pg_class WHERE oid = $Rm")."$yj;$Pb".indexes_sql($R);return
rtrim($I,';');}$I="CREATE TABLE ".table($P['Name'])." (\n    ";$Pm=q(table($P['Name']));foreach($o
as$n){$Il="";if($n['default']=="nextval('$P[Name]_$n[field]_seq')"){$Il=table("$P[Name]_$n[field]_seq");$n['default']=null;$n['full_type']=preg_replace('~int(eger)?~','serial',$n['full_type']);}$uj=idf_escape($n['field']).' '.full_type_sql($n).preg_replace_callback('~(nextval\(\')([^.\']+)\'~',function(array$A){return$A[1].str_replace("'","''",table(idf_unescape($A[2])))."'";},default_value($n)).($n['null']?"":" NOT NULL");$Vk[]=$uj;if(preg_match('~nextval\(\'([^\']+)\'\)~',$n['default'],$bh)){$El=$bh[1];$hm=first(get_rows((min_version(10)?"SELECT *, cache_size AS cache_value FROM pg_sequences WHERE schemaname = current_schema() AND sequencename = ".q(idf_unescape($El)):"SELECT * FROM $El"),null,"-- "));$Dl=table(idf_unescape($El));$Gl[]=($Am=="DROP+CREATE"?"DROP SEQUENCE IF EXISTS $Dl;\n":"")."CREATE SEQUENCE $Dl INCREMENT $hm[increment_by] MINVALUE $hm[min_value] MAXVALUE $hm[max_value]"." CACHE $hm[cache_value];";if(get_val("SELECT pg_get_serial_sequence($Pm, ".q($n['field']).")"))$Hl[]="\n\nALTER SEQUENCE $Dl OWNED BY ".table($P['Name']).".".idf_escape($n['field']).";";if($La)$Fl[]=$Dl;}elseif($La&&$n['auto_increment']){$Dl=($Il?"":get_val("SELECT pg_get_serial_sequence($Pm, ".q($n['field']).")::regclass"));$Fl[]=($Dl?table(idf_unescape($Dl)):$Il);}}if(!empty($Gl))$I=implode("\n\n",$Gl)."\n\n$I";$fk="";foreach(indexes($R)as$Jf=>$v){if($v['type']=='PRIMARY'){$fk=$Jf;$Vk[]="CONSTRAINT ".idf_escape($Jf)." PRIMARY KEY (".implode(', ',array_map('Adminer\idf_escape',$v['columns'])).")";}}foreach(driver()->checkConstraints($R)as$Vb=>$Xb)$Vk[]="CONSTRAINT ".idf_escape($Vb)." CHECK ($Xb)";$I
.=implode(",\n    ",$Vk)."\n)";$I
.=$yj;$I
.=(min_version(12)?"":"\nWITH (oids = ".($P['Oid']?'true':'false').")").";";$I
.=implode($Hl);$I
.=$Pb;$I
.=indexes_sql($R,$fk);foreach(array_filter($Fl)as$Dl){$hm=first(get_rows("SELECT last_value, is_called::int FROM $Dl",null,"-- "));if($hm['is_called'])$I
.="\n\nDO \$\$ BEGIN PERFORM setval(".q($Dl).", $hm[last_value]); END \$\$;";}return
rtrim($I,';');}function
truncate_sql($R){return"TRUNCATE ".table($R);}function
truncate_all_sql(array$T){return($T?"TRUNCATE ".implode(", ",array_map('Adminer\table',$T)).";\n\n":"");}function
trigger_sql($R){$P=table_status1($R);$I="";$Cb=(min_version(13)?array_flip(get_vals("SELECT tgname FROM pg_trigger WHERE tgrelid = ".driver()->tableOid($R)." AND tgparentid != 0")):[]);foreach(array_diff_key(triggers($R),$Cb)as$En=>$Dn){$Fn=trigger($En,$P['Name']);$I
.="\nCREATE TRIGGER ".idf_escape($Fn['Trigger'])." $Fn[Timing] $Fn[Event] ON ".table($P['Name'])." $Fn[Type] $Fn[Statement];;\n";}return$I;}function
use_sql($wc,$Am=""){$B=idf_escape($wc);$I="";if(preg_match('~CREATE~',$Am)){if($Am=="DROP+CREATE")$I="DROP DATABASE IF EXISTS $B;\n";$I
.="CREATE DATABASE $B;\n";}return"$I\\connect $B";}function
use_schema_sql($L,$Am){$B=idf_escape($L);$I="";if(preg_match('~CREATE~',$Am)){if($Am=="DROP+CREATE")$I="DROP SCHEMA IF EXISTS $B CASCADE;\n";$I
.="CREATE SCHEMA IF NOT EXISTS $B;\n";$f=schema_comment($L);if($f!="")$I
.="COMMENT ON SCHEMA $B IS ".q($f).";\n";}return$I."SET search_path TO $B";}function
show_variables(){return
get_rows("SHOW ALL");}function
process_list(){return
get_rows("SELECT * FROM pg_stat_activity ORDER BY ".(min_version(9.2)?"pid":"procpid"));}function
convert_field(array$n){if(preg_match('~^(geometry|geography)$~',$n["type"])&&strpos($n["full_type"],"[")===false)return"ST_AsEWKT(".idf_escape($n["field"]).")";}function
unconvert_field(array$n,$I){return($n["composite"]?"$I::".full_type_sql($n):$I);}function
support($Zd){return
preg_match('~^(check|columns|comment|database|drop_col|dump|descidx|fast_status|indexes|kill|partial_indexes|routine'.'|routine_default|scheme|sequence|sql|table|trigger|type|variables|view'.(min_version(9.3)?'|materializedview':'').(min_version(11)?'|procedure':'').(connection()->flavor=='cockroach'?'':'|deferrable').(connection()->flavor=='cockroach'?'':'|transaction_ddl').(connection()->flavor=='cockroach'||!min_version(9.1)?'':'|extension').(connection()->flavor=='cockroach'||!min_version(9.2)?'':'|concurrent_indexes').(connection()->flavor=='cockroach'?'':'|processlist').')$~',$Zd);}function
kill_process($t){return
queries("SELECT pg_terminate_backend(".number($t).")");}function
max_connections(){return
get_val("SHOW max_connections");}}add_driver("sqlite","SQLite");if(isset($_GET["sqlite"])){define('Adminer\DRIVER',"sqlite");if(class_exists("SQLite3")&&$_GET["ext"]!="pdo"){abstract
class
SqliteDb
extends
SqlDb{var$extension="SQLite3";private$link;function
attach(array$N,$V,#[\SensitiveParameter]
$E){$this->link=new
\SQLite3($N["path"]);if(method_exists($this->link,'setAuthorizer'))$this->link->setAuthorizer([$this,'authorize']);$_o=\SQLite3::version();$this->server_info=$_o["versionString"];return'';}function
query($G,$Rn=false){$H=adminer()->executeQuery($G,function()use($G){return@$this->link->query($G);});$this->error="";if(!$H){$this->errno=$this->link->lastErrorCode();$this->error=$this->link->lastErrorMsg();return
false;}elseif($H->numColumns())return
new
Result($H);$this->affected_rows=$this->link->changes();return
true;}function
quote($Q){return(is_utf8($Q)?"'".$this->link->escapeString($Q)."'":"x'".bin2hex($Q)."'");}}class
Result{var$num_rows;private$result,$offset=0;function
__construct($H){$this->result=$H;}function
fetch_assoc(){return$this->result->fetchArray(SQLITE3_ASSOC);}function
fetch_row(){return$this->result->fetchArray(SQLITE3_NUM);}function
fetch_field(){$Qn=[1=>"integer","real","text","blob","null"];$d=$this->offset++;return(object)["name"=>$this->result->columnName($d),"native_type"=>$Qn[$this->result->columnType($d)],];}}}elseif(extension_loaded("pdo_sqlite")){abstract
class
SqliteDb
extends
PdoDb{var$extension="PDO_SQLite";function
attach(array$N,$V,#[\SensitiveParameter]
$E){$I=$this->dsn(DRIVER.":".$N["path"],"","",[],(class_exists('Pdo\Sqlite')?'Pdo\Sqlite':'PDO'));if(!$I&&method_exists($this->pdo,'setAuthorizer'))$this->pdo->setAuthorizer([$this,'authorize']);return$I;}function
quote($Q){return(is_utf8($Q)?parent::quote($Q):"x'".bin2hex($Q)."'");}function
store_result($H=null){$sa=$this->affected_rows;$I=parent::store_result($H);if(!$H&&$I===true)$this->affected_rows=$sa;return$I;}}}if(class_exists('Adminer\SqliteDb')){class
Db
extends
SqliteDb{private$attaching=false;private$total_changes=0;function
attach(array$N,$V,#[\SensitiveParameter]
$E){parent::attach($N,$V,$E);$this->total_changes=0;$this->query("PRAGMA foreign_keys = 1");$this->query("PRAGMA busy_timeout = 500");return'';}function
query($G,$Rn=false){$I=parent::query($G,$Rn);if($this->affected_rows){$H=parent::query("SELECT total_changes()");$J=($H?$H->fetch_row():false);if($J){if($J[0]==$this->total_changes)$this->affected_rows=0;$this->total_changes=$J[0];}}return$I;}function
select_db($p){if(preg_match('~^file:~',$p)&&!check_sqlite_name($p))return
false;$G="ATTACH ".$this->quote(preg_match("~(^[/\\\\]|:)~",$p)?$p:dirname($_SERVER["SCRIPT_FILENAME"])."/$p")." AS a";$this->attaching=true;$Ia=is_readable(file_from_uri($p))&&$this->query($G);$this->attaching=false;if($Ia)return!self::attach(server_parts(["path"=>$p]),'','');return
false;}function
authorize($ia,$Ca){return($ia!=24||$Ca===''||$this->attaching?0:1);}}}class
Driver
extends
SqlDriver{static$extensions=["SQLite3","PDO_SQLite"];static$jush="sqlite";static$passwords=false;static$serverFile=true;protected$types=[["integer"=>0,"real"=>0,"numeric"=>0,"text"=>0,"blob"=>0]];var$insertFunctions=["date"=>"current_date","time"=>"current_timestamp",];var$editFunctions=["^(?!.*(char|clob|text|blob))."=>"+/-","char|clob|text"=>"||",];var$fulltextOperator="MATCH";var$functions=["hex","length","lower","round","unixepoch","upper"];var$grouping=["avg","count","count distinct","group_concat","max","min","sum"];function
operators($Km){$I=["=","<",">","<=",">=","!=","&","LIKE","LIKE %%","IN","BETWEEN","IS NULL","NOT LIKE","NOT IN","IS NOT NULL"];if(preg_match('~^fts\d+$~i',(string)idx($Km,"Engine")))$I[]="MATCH";$I[]="SQL";return$I;}static
function
connect($N,$V,#[\SensitiveParameter]
$E){return
parent::connect(":memory:","","");}function
__construct(Db$g){parent::__construct($g);if(min_version(3.31,0,$g))$this->generated=["STORED","VIRTUAL"];if(min_version(3.37,0,$g))$this->types[0]["any"]=0;}function
structuredTypes(){return
array_keys($this->types[0]);}function
quoteBinary($jl){return"x".q(bin2hex($jl));}function
typeName(\stdClass$n){$I=strtolower(idx((array)$n,'sqlite:decl_type',parent::typeName($n)));return
idx(["string"=>"text","double"=>"real"],$I,$I);}function
engines(){$I=["table"];if(min_version("3.8.2")){if(min_version(3.37)){$I[]="STRICT";$I[]="STRICT, WITHOUT ROWID";}$I[]="WITHOUT ROWID";}return$I;}private
function
isVirtual(array$S){$xd=$S["Engine"];return$xd!=""&&!in_array($xd,array_merge(["view"],$this->engines()));}function
supportsIndex(array$S){return!is_view($S)&&!$this->isVirtual($S);}function
supportsAlterIndex(array$S){return$this->supportsIndex($S);}function
supportsAlterTable(array$Km){return!$this->isVirtual($Km);}function
shadowTables($R){$I=[];if(min_version(3.37)){foreach(get_vals("SELECT name FROM pragma_table_list WHERE schema = 'main' AND type = 'shadow' ORDER BY name")as$B){if(preg_match('(^'.preg_quote($R).'_[^_]*$)',$B))$I[]=["table"=>$B,"ns"=>""];}}return$I;}function
fulltextSql($B,array$v,$G,$ab){return
idf_escape($B)." MATCH ".q($G);}function
insertUpdate($R,array$K,array$fk){$xo=[];foreach($K
as$O)$xo[]="(".implode(", ",$O).")";return
queries("REPLACE INTO ".table($R)." (".implode(", ",array_keys(reset($K))).") VALUES\n".implode(",\n",$xo));}function
tableHelp($B,$jg=false){if(preg_match('~^sqlite_(seq|stat.)~',$B,$A))return"fileformat2.html#$A[1]tab";if(preg_match('~^sqlite(_temp)?_(master|schema)$~',$B))return"schematab.html";}function
checkConstraints($R){$i=get_val("SELECT sql FROM sqlite_master WHERE type = 'table' AND name = ".q($R),0,$this->conn);preg_match_all('~\s(?:CONSTRAINT\s+("(?:[^"]|"")*"|`(?:[^`]|``)*`|\[[^]]*]|\S+)\s+)?CHECK\s*(\(((?>[^()]+)|(?2))*\))~',$i,$bh,PREG_SET_ORDER);$I=[];foreach($bh
as$A){$Bb=trim(substr($A[2],1,-1));$I[$A[1]!=""?idf_unescape($A[1]):$Bb]=$Bb;}return$I;}function
allFields(){$I=[];if(min_version(3.16)){$K=get_rows('SELECT m.name AS tab, p.name AS field, p.type, p."notnull", p.pk AS '.idf_escape("primary")."
FROM sqlite_master m, pragma_table_".(min_version(3.31)?"x":"")."info(m.name) p
WHERE m.type IN ('table', 'view')".(min_version(3.31)?"
AND p.hidden != 1":"").(min_version(3.37)?"
AND m.name NOT IN (SELECT name FROM pragma_table_list WHERE type = 'shadow')":"")."
ORDER BY (m.name LIKE 'sqlite_%'), m.name, p.cid",$this->conn);foreach($K
as$J){$J["type"]=type_affinity($J["type"]);$J["null"]=!$J["notnull"];$I[$J["tab"]][]=$J;}}else$I=parent::allFields();return$I;}}function
idf_escape($u){return'"'.str_replace('"','""',$u).'"';}function
table($u){return
idf_escape($u);}function
get_databases($se){return[];}function
limit($G,$Z,$z,$xi=0,$Cl=" "){return" $G$Z".($z?$Cl."LIMIT $z".($xi?" OFFSET $xi":""):"");}function
limit1($R,$G,$Z,$Cl="\n"){return(preg_match('~^INTO~',$G)||get_val("SELECT sqlite_compileoption_used('ENABLE_UPDATE_DELETE_LIMIT')")?limit($G,$Z,1,0,$Cl):" $G WHERE rowid = (SELECT rowid FROM ".table($R).$Z.$Cl."LIMIT 1)");}function
db_collation($k,array$Ib){return
get_val("PRAGMA encoding");}function
logged_user(){return
get_current_user();}function
virtual_module($im){return(preg_match('~^CREATE\s+VIRTUAL\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?(?:"[^"]*+"|`[^`]*+`|\[[^\]]*+\]|[^\s(]+)\s+USING\s+([a-z0-9_]+)~i',$im,$A)?$A[1]:"");}function
parse_comments($im){$I=[];if(virtual_module($im)!="")return$I;preg_match_all('~\'(?:[^\']|\'\')*\'|"(?:[^"]|"")*"|`(?:[^`]|``)*`|\[[^]]*]|--[^\n]*|/\*.*?\*/|[(),\n]|[^-/\'"`[(),\n]+|[-/]~s',$im,$bh);$Jc=0;$Uh=[];$Dg="";$hi=true;foreach($bh[0]as$vn){if(preg_match('~^--~',$vn)){if($Jc==1&&!$hi){$B=($Dg=="("?"":($Dg==","?idx($Uh,count($Uh)-2):end($Uh)));if(is_string($B))$I[$B]=trim(substr($vn,2));}}elseif($vn=="\n")$hi=true;elseif(trim($vn)!=""&&!preg_match('~^/\*~',$vn)){$hi=false;$Dg=($Jc==1&&$vn==","?",":($Jc==0&&$vn=="("?"(":""));if($Dg)$Uh[]=false;elseif($Jc==1&&end($Uh)===false&&$vn!="("&&$vn!=")"){$yk=preg_match('~^[\'"`[]~',$vn);$No=($yk?idf_unescape($vn):preg_replace('~\s.*~s','',trim($vn)));$Uh[count($Uh)-1]=($yk||!preg_match('~^(CONSTRAINT|PRIMARY|UNIQUE|CHECK|FOREIGN)$~i',$No)?$No:null);}$Jc+=($vn=="("?1:($vn==")"?-1:0));}}return$I;}function
tables_list(){return
get_key_vals("SELECT name, type FROM sqlite_master WHERE type IN ('table', 'view')".(min_version(3.37)?" AND name NOT IN (SELECT name FROM pragma_table_list WHERE type = 'shadow')":"")."
ORDER BY (name LIKE 'sqlite_%'), name");}function
count_tables(array$j){return[];}function
db_status(){$nj=get_val("PRAGMA page_size");$Be=get_val("PRAGMA freelist_count")*$nj;return["Data_length"=>get_val("PRAGMA page_count")*$nj-$Be,"Index_length"=>0,"Data_free"=>$Be,];}function
table_status($B="",$Yd=false){$I=[];$K=[];if(!$Yd&&$B==""){connection()->query("PRAGMA optimize = 0x10002");$K=get_key_vals("SELECT tbl, MAX(CAST(stat AS integer)) FROM sqlite_stat1 GROUP BY tbl");}foreach(get_rows("SELECT name AS Name, type AS Engine, sql, 'rowid' AS Oid, '' AS Auto_increment".(min_version(3.37)?", name IN (SELECT name FROM pragma_table_list WHERE type = 'shadow') AS dependent":"")." FROM sqlite_master WHERE type IN ('table', 'view') ".($B!=""?"AND name = ".q($B):"ORDER BY (name LIKE 'sqlite_%'), name"))as$J){if($J["Engine"]=="table"){$im=preg_replace('~(?:\s|--[^\n]*|/\*.*?\*/)+$~s','',$J["sql"]);$Cm=preg_replace('~.*\)~s','',$im);$J["Engine"]=virtual_module($J["sql"])?:(implode(", ",array_filter([(preg_match('~\bSTRICT\b~i',$Cm)?"STRICT":0),(preg_match('~\bWITHOUT\s+ROWID\b~i',$Cm)?"WITHOUT ROWID":0),]))?:"table");$J["Comment"]=idx(parse_comments($J["sql"]),"","");}unset($J["sql"]);$J["Rows"]=idx($K,$J["Name"],0);$I[$J["Name"]]=$J;}if(!$Yd){foreach(get_rows("SELECT * FROM sqlite_sequence".($B!=""?" WHERE name = ".q($B):""),null,"")as$J)$I[$J["name"]]["Auto_increment"]=$J["seq"];}return$I;}function
is_view(array$S){return$S["Engine"]=="view";}function
fk_support(array$S){return!get_val("SELECT sqlite_compileoption_used('OMIT_FOREIGN_KEY')");}function
type_affinity($U){$U=strtolower($U);return(preg_match('~int~i',$U)?"integer":(preg_match('~char|clob|text~i',$U)?"text":(preg_match('~blob~i',$U)?"blob":(preg_match('~real|floa|doub~i',$U)?"real":(preg_match('~any~i',$U)?"any":"numeric")))));}function
fields($R){$I=[];$im=get_val("SELECT sql FROM sqlite_master WHERE type = 'table' AND name = ".q($R));$kk=["select"=>1,"where"=>1,"order"=>1];if(!preg_match('~^sqlite(_temp)?_(master|schema)$~',$R))$kk+=["insert"=>1,"update"=>1];$De=preg_match('~^fts\d+$~i',virtual_module($im));$Pb=parse_comments($im);foreach(get_rows("PRAGMA table_".(min_version(3.31)?"x":"")."info(".table($R).")")as$J){if($J["hidden"]==1)continue;$B=$J["name"];$U=strtolower($J["type"]);$l=$J["dflt_value"];preg_match('~^(.+?)\s*(?:\((.*)\))?$~s',$U,$Dj);$yk=preg_match("~^'(?:[^']|'')*'$~",$l);$I[$B]=["field"=>$B,"type"=>($De?"text":($Dj?$Dj[1]:type_affinity($U))),"full_type"=>$U,"length"=>($De?"":idx($Dj,2,"")),"default"=>($yk?idf_unescape($l):($l=="NULL"?null:$l)),"default_sql"=>($l!==null&&!$yk&&$l!="NULL"&&!is_numeric($l)),"null"=>!$J["notnull"],"privileges"=>$kk,"primary"=>$J["pk"],"comment"=>idx($Pb,$B,""),];if($J["pk"]&&preg_match('~\bAUTOINCREMENT\b~i',$im))$I[$B]["auto_increment"]=true;}$u='[(,]\s*(("[^"]*+")+|[a-z0-9_]+)';$Qk='(?:[^,()\']|\'[^\']*+\'|\([^)]*+\))*?';preg_match_all('~'.$u.'\s+text\b'.$Qk.'COLLATE\s+(\'[^\']+\'|[a-z0-9_]+)~i',$im,$bh,PREG_SET_ORDER);foreach($bh
as$A){$B=idf_unescape($A[1]);if($I[$B])$I[$B]["collation"]=trim($A[3],"'");}preg_match_all('~'.$u.'\s'.$Qk.'GENERATED\s+ALWAYS\s+AS\s*\((.+?)\)\s+(STORED|VIRTUAL)~i',$im,$bh,PREG_SET_ORDER);foreach($bh
as$A){$B=idf_unescape($A[1]);if($I[$B]){$I[$B]["default"]=$A[3];$I[$B]["generated"]=strtoupper($A[4]);}}return$I;}function
indexes($R,$h=null){$h=connection($h);$I=[];$im=get_val("SELECT sql FROM sqlite_master WHERE type = 'table' AND name = ".q($R),0,$h);if(preg_match('~^fts\d+$~i',virtual_module($im)))return[$R=>["type"=>"FULLTEXT","columns"=>array_keys(fields($R)),"lengths"=>[],"descs"=>[]]];if(preg_match('~\bPRIMARY\s+KEY\s*\((([^)"]+|"[^"]*"|`[^`]*`)++)~i',$im,$A)){$I[""]=["type"=>"PRIMARY","columns"=>[],"lengths"=>[],"descs"=>[]];preg_match_all('~((("[^"]*+")+|(?:`[^`]*+`)+)|(\S+))(\s+(ASC|DESC))?(,\s*|$)~i',$A[1],$bh,PREG_SET_ORDER);foreach($bh
as$A){$I[""]["columns"][]=idf_unescape($A[2]).$A[4];$I[""]["descs"][]=(preg_match('~DESC~i',$A[5])?'1':null);}}if(!$I){foreach(get_rows("PRAGMA table_info(".table($R).")",$h)as$J){if($J["pk"])$I[""]=["type"=>"PRIMARY","columns"=>[$J["name"]],"lengths"=>[],"descs"=>[null]];}}$qm=get_key_vals("SELECT name, sql FROM sqlite_master WHERE type = 'index' AND tbl_name = ".q($R),$h);foreach(get_rows("PRAGMA index_list(".table($R).")",$h)as$J){$B=$J["name"];$v=["type"=>($J["unique"]?"UNIQUE":"INDEX")];$v["lengths"]=[];$v["descs"]=[];foreach(get_rows("PRAGMA index_info(".idf_escape($B).")",$h)as$hl){$v["columns"][]=$hl["name"];$v["descs"][]=null;}if(preg_match('~^CREATE( UNIQUE)? INDEX '.preg_quote(idf_escape($B).' ON '.idf_escape($R),'~').' \((.*)\)$~i',$qm[$B],$Kk)){preg_match_all('/("[^"]*+")+( DESC)?/',$Kk[2],$bh);foreach($bh[2]as$x=>$X){if($X)$v["descs"][$x]='1';}}if(!$I[""]||$v["type"]!="UNIQUE"||$v["columns"]!=$I[""]["columns"]||$v["descs"]!=$I[""]["descs"]||!preg_match("~^sqlite_~",$B))$I[$B]=$v;}return$I;}function
foreign_keys($R){$I=[];foreach(get_rows("PRAGMA foreign_key_list(".table($R).")")as$J){$q=&$I[$J["id"]];if(!$q)$q=$J;$q["source"][]=$J["from"];$q["target"][]=$J["to"];}return$I;}function
view($B){return["select"=>preg_replace('~^(?:[^`"[]+|`[^`]*`|"[^"]*")* AS\s+(?=\S)~iU','',get_val("SELECT sql FROM sqlite_master WHERE type = 'view' AND name = ".q($B)))];}function
collations(){return(isset($_GET["create"])?get_vals("PRAGMA collation_list",1):[]);}function
information_schema($k,$L=""){return
false;}function
error(){return
h(connection()->error);}function
check_sqlite_name($B){$Ud="db|sdb|sqlite";$go=(connection()->extension=="PDO_SQLite"&&PHP_VERSION_ID>=80100?"file:[^?#%\\0]+\\.($Ud)(\\?[^\\0]*)?|":"");if(!preg_match("~^($go(?!file:)[^\\0]*\\.($Ud))\\z~",$B)){connection()->error=sprintf('Please use one of these file extensions: %s.',str_replace("|",", ",$Ud));return
false;}return
true;}function
file_from_uri($B){return(preg_match('~^file:(//[^/]*)?(/(?=[a-zA-Z]:))?([^?]*)~',$B,$A)?$A[3]:$B);}function
create_database($k,$Hb){if(file_exists(file_from_uri($k))){connection()->error='File exists.';return
false;}if(!check_sqlite_name($k))return
false;try{$_=new
Db();$_->attach(server_parts(["path"=>$k]),'','');}catch(\Exception$Kd){connection()->error=$Kd->getMessage();return
false;}$_->query('PRAGMA encoding = "UTF-8"');$_->query('CREATE TABLE adminer (i)');$_->query('DROP TABLE adminer');return
true;}function
drop_databases(array$j){connection()->attach(server_parts(["path"=>":memory:"]),'','');foreach($j
as$k){if(!check_sqlite_name($k))return
false;if(!@unlink(file_from_uri($k))){connection()->error='File exists.';return
false;}}return
true;}function
rename_database($B,$Hb){if(!check_sqlite_name($B))return
false;connection()->attach(server_parts(["path"=>":memory:"]),'','');connection()->error='File exists.';return@rename(file_from_uri(DB),file_from_uri($B));}function
auto_increment(){return" PRIMARY KEY AUTOINCREMENT";}function
alter_table($R,$B,array$o,array$ue,$f,$xd,$Hb,$La,$Aj){$jo=($R==""||$ue||$xd||$f!==null);foreach($o
as$n){if($n[0]!=""||!$n[1]||$n[2]||$n[1][5]){$jo=true;break;}}$b=[];$gj=[];foreach($o
as$n){if($n[1]){$b[]=($jo?$n[1]:"ADD ".implode($n[1]));if($n[0]!="")$gj[$n[0]]=$n[1][0];}}if(!$jo){foreach($b
as$X){if(!queries("ALTER TABLE ".table($R)." $X"))return
false;}if($R!=$B&&!queries("ALTER TABLE ".table($R)." RENAME TO ".table($B)))return
false;}elseif(!recreate_table($R,$B,$b,$gj,$ue,$La,[],"","",$xd,$f))return
false;if($La){queries("BEGIN");queries("UPDATE sqlite_sequence SET seq = $La WHERE name = ".q($B));if(!connection()->affected_rows)queries("INSERT INTO sqlite_sequence (name, seq) VALUES (".q($B).", $La)");queries("COMMIT");}return
true;}function
recreate_table($R,$B,array$o,array$gj,array$ue,$La="",$w=[],$fd="",$la="",$xd="",$f=null){if($R!=""){if(!$o){foreach(fields($R)as$x=>$n){if($w)$n["auto_increment"]=0;$o[]=process_field($n,$n);$gj[$x]=idf_escape($x);}}$gk=false;foreach($o
as$n){if($n[6])$gk=true;}$hd=[];foreach($w
as$x=>$X){if($X[2]=="DROP"){$hd[$X[1]]=true;unset($w[$x]);}}foreach(indexes($R)as$rg=>$v){$e=[];foreach($v["columns"]as$x=>$d){if(!$gj[$d])continue
2;$e[]=$gj[$d].($v["descs"][$x]?" DESC":"");}if(!$hd[$rg]){if($v["type"]!="PRIMARY"||!$gk)$w[]=[$v["type"],$rg,$e];}}foreach($w
as$x=>$X){if($X[0]=="PRIMARY"){unset($w[$x]);$ue[]="  PRIMARY KEY (".implode(", ",$X[2]).")";}elseif(preg_match('~^sqlite_autoindex_~',$X[1])){unset($w[$x]);$ue[]="  UNIQUE (".implode(", ",$X[2]).")";}}foreach(foreign_keys($R)as$rg=>$q){foreach($q["source"]as$x=>$d){if(!$gj[$d])continue
2;$q["source"][$x]=idf_unescape($gj[$d]);}if(!isset($ue[" $rg"]))$ue[]=" ".format_foreign_key($q);}queries("PRAGMA foreign_keys = 0");queries("PRAGMA legacy_alter_table = 1");queries("BEGIN");}$ob=[];$Pb=[];foreach($o
as$n){if(preg_match('~GENERATED~',$n[3]))unset($gj[array_search($n[0],$gj)]);if(preg_match("~^ COMMENT ('.*')$~s",$n[5],$A))$Pb[count($ob)]=idf_unescape($A[1]);unset($n[5]);$ob[]="  ".implode($n);}$ob=array_merge($ob,array_values(array_filter($ue)));foreach(driver()->checkConstraints($R)as$x=>$sb){if($x!=$fd)$ob[]=" ".($x!=$sb?" CONSTRAINT ".idf_escape($x):"")." CHECK ($sb)";}if($la)$ob[]="  $la";$gn=($R!=""&&$R==$B?"adminer_$B":$B);if($R!=""&&(!$xd||$f===null)){$P=table_status1($R);$xd=$xd?:idx($P,"Engine");$f=($f===null?idx($P,"Comment",""):$f);}$Qg=function($in){return($in!=""?" -- ".preg_replace('~[\r\n]+~',' ',$in):"");};$i="CREATE TABLE ".table($gn)." (".$Qg($f)."\n";foreach($ob
as$s=>$nb)$i
.=$nb.($s<count($ob)-1?",":"").$Qg(idx($Pb,$s))."\n";if(!queries("$i)".($xd!="table"&&in_array($xd,driver()->engines())?" $xd":"")))return
false;if($R!=""){if($gj&&!queries("INSERT INTO ".table($gn)." (".implode(", ",$gj).") SELECT ".implode(", ",array_map('Adminer\idf_escape',array_keys($gj)))." FROM ".table($R)))return
false;$Jn=[];foreach(triggers($R)as$Hn=>$on){$Fn=trigger($Hn,$R);$Jn[]="CREATE TRIGGER ".idf_escape($Hn)." ".implode(" ",$on)." ON ".table($B)."\n$Fn[Statement]";}$La=$La?"":get_val("SELECT seq FROM sqlite_sequence WHERE name = ".q($R));if(!queries("DROP TABLE ".table($R))||($R==$B&&!queries("ALTER TABLE ".table($gn)." RENAME TO ".table($B)))||!alter_indexes($B,$w))return
false;if($La)queries("UPDATE sqlite_sequence SET seq = $La WHERE name = ".q($B));foreach($Jn
as$Fn){if(!queries($Fn))return
false;}if(get_rows("PRAGMA foreign_key_check(".table($B).")")){connection()->error="FOREIGN KEY constraint failed";return
false;}queries("COMMIT");queries("PRAGMA foreign_keys = 1");queries("PRAGMA legacy_alter_table = 0");}return
true;}function
index_sql($R,$U,$B,$e){return"CREATE $U ".($U!="INDEX"?"INDEX ":"").idf_escape($B!=""?$B:uniqid($R."_"))." ON ".table($R)." $e";}function
alter_indexes($R,$b){foreach($b
as$fk){if($fk[0]=="PRIMARY")return
recreate_table($R,$R,[],[],[],"",$b);}foreach(array_reverse($b)as$X){if(!queries($X[2]=="DROP"?"DROP INDEX ".idf_escape($X[1]):index_sql($R,$X[0],$X[1],"(".implode(", ",$X[2]).")")))return
false;}return
true;}function
truncate_tables(array$T){return
apply_queries("DELETE FROM",$T);}function
drop_views(array$Bo){return
apply_queries("DROP VIEW",$Bo);}function
drop_tables(array$T){return
apply_queries("DROP TABLE",$T);}function
move_tables(array$T,array$Bo,$cn){return
false;}function
trigger($B,$R){if($B=="")return["Statement"=>"BEGIN\n\t;\nEND"];$u='(?:[^`"\s]+|`[^`]*`|"[^"]*")+';$In=trigger_options();preg_match("~^CREATE\\s+TRIGGER\\s*$u\\s*(".implode("|",$In["Timing"]).")\\s+([a-z]+)(?:\\s+OF\\s+($u))?\\s+ON\\s*$u\\s*(?:FOR\\s+EACH\\s+ROW\\s+)?(.*)~is",get_val("SELECT sql FROM sqlite_master WHERE type = 'trigger' AND name = ".q($B)),$A);if(!$A)return[];$si=$A[3];return["Timing"=>strtoupper($A[1]),"Event"=>strtoupper($A[2]).($si?" OF":""),"Of"=>idf_unescape($si),"Trigger"=>$B,"Statement"=>$A[4],];}function
triggers($R){$I=[];$In=trigger_options();foreach(get_rows("SELECT * FROM sqlite_master WHERE type = 'trigger' AND tbl_name = ".q($R))as$J){preg_match('~^CREATE\s+TRIGGER\s*(?:[^`"\s]+|`[^`]*`|"[^"]*")+\s*('.implode("|",$In["Timing"]).')\s*(.*?)\s+ON\b~i',$J["sql"],$A);$I[$J["name"]]=[$A[1],$A[2]];}return$I;}function
trigger_options(){return["Timing"=>["BEFORE","AFTER","INSTEAD OF"],"Event"=>["INSERT","UPDATE","UPDATE OF","DELETE"],"Type"=>["FOR EACH ROW"],];}function
last_id($H){return
get_val("SELECT LAST_INSERT_ROWID()");}function
explain(Db$g,$G){return$g->query("EXPLAIN QUERY PLAN $G");}function
found_rows(array$S,array$Z){}function
types($Ud=false){return[];}function
create_sql($R,$La,$Am){$I=get_val("SELECT sql FROM sqlite_master WHERE type IN ('table', 'view') AND name = ".q($R));foreach(indexes($R)as$B=>$v){if($B==''||$v['type']=='FULLTEXT')continue;$I
.=";\n\n".index_sql($R,$v['type'],$B,"(".implode(", ",array_map('Adminer\idf_escape',$v['columns'])).")");}return$I;}function
truncate_sql($R){return"DELETE FROM ".table($R);}function
use_sql($wc,$Am=""){return"";}function
trigger_sql($R){return
implode(get_vals("SELECT sql || ';;\n' FROM sqlite_master WHERE type = 'trigger' AND tbl_name = ".q($R)));}function
show_variables(){$I=[];foreach(get_rows("PRAGMA pragma_list")as$J){$B=$J["name"];if($B!="pragma_list"&&$B!="compile_options"){$I[$B]=[$B,''];foreach(get_rows("PRAGMA $B")as$J)$I[$B][1].=implode(", ",$J)."\n";}}return$I;}function
show_status(){$I=[];foreach(get_vals("PRAGMA compile_options")as$Pi)$I[]=explode("=",$Pi,2)+['',''];return$I;}function
convert_field(array$n){}function
unconvert_field(array$n,$I){return$I;}function
support($Zd){return
preg_match('~^(check|columns|comment|database|drop_col|dump|fast_status|indexes|descidx|move_col|sql|status|table|transaction_ddl|trigger|variables|view|view_trigger)$~',$Zd);}}add_driver("mssql","MS SQL");if(isset($_GET["mssql"])){define('Adminer\DRIVER',"mssql");if(extension_loaded("sqlsrv")&&$_GET["ext"]!="pdo"){class
Db
extends
SqlDb{var$extension="SQLSRV";var$timeout=0;private$link,$result,$warnings,$transaction=false;private$query_timeout=0;private
function
get_error(){$this->error="";foreach(sqlsrv_errors()as$m){$this->errno=$m["code"];$this->error
.="$m[message]\n";}$this->error=rtrim($this->error);}function
attach(array$N,$V,#[\SensitiveParameter]
$E){sqlsrv_configure("WarningsReturnAsErrors",0);$Wb=["UID"=>$V,"PWD"=>$E,"CharacterSet"=>"UTF-8","ReturnDatesAsStrings"=>true];if(isset($_GET["sql"])&&!self::$instance)$Wb["MultipleActiveResultSets"]=false;$sm=adminer()->connectSsl();if(isset($sm["Encrypt"]))$Wb["Encrypt"]=$sm["Encrypt"];if(isset($sm["TrustServerCertificate"]))$Wb["TrustServerCertificate"]=$sm["TrustServerCertificate"];$k=adminer()->database();if($k!="")$Wb["Database"]=$k;$Sj=$N["port"];$this->link=@sqlsrv_connect($N["host"].($Sj?",$Sj":""),$Wb);if($this->link){$Of=sqlsrv_server_info($this->link);$this->server_info=$Of['SQLServerVersion'];}else$this->get_error();return($this->link?'':$this->error);}function
quote($Q){return
unicode_prefix($Q)."'".str_replace("'","''",$Q)."'";}function
select_db($wc){return$this->query(use_sql($wc));}function
query($G,$Rn=false){$H=$this->execute($G);$this->error="";if(!$H){$this->get_error();return
false;}return$this->store_result($H);}function
multi_query($G){$this->result=$this->execute($G);$this->error="";if(!$this->result){$this->get_error();return
false;}return
true;}private
function
execute($G){return
adminer()->executeQuery($G,function()use($G){return
sqlsrv_query($this->link,$G,[],$this->options());});}private
function
options(){$I=["QueryTimeout"=>($this->timeout?:$this->query_timeout)];$this->timeout=0;return$I;}function
timeout($Kh){$this->query_timeout=(int)ceil($Kh/1000);return
true;}function
store_result($H=null){if(!$H)$H=$this->result;if(!$H)return
false;$this->warnings=sqlsrv_errors(SQLSRV_ERR_WARNINGS);if(sqlsrv_field_metadata($H))return
new
Result($H);$this->affected_rows=sqlsrv_rows_affected($H);return
true;}function
next_result(){if(!$this->result)return
false;$I=sqlsrv_next_result($this->result);if($I===false){$this->get_error();$this->result=null;return
true;}return!!$I;}function
warnings(){$I=[];foreach((array)$this->warnings
as$Eo)$I[]=$Eo["message"];return$I;}function
inTransaction(){return$this->transaction||(isset($_GET["sql"])&&get_val("SELECT @@TRANCOUNT",0,$this));}private
function
transaction_command($G,$r){return
adminer()->executeQuery($G,function()use($r){return$r($this->link);});}function
begin(){$this->transaction=$this->transaction_command("BEGIN",'sqlsrv_begin_transaction');if(!$this->transaction)$this->get_error();return$this->transaction;}function
commit(){if($this->transaction&&!$this->transaction_command("COMMIT",'sqlsrv_commit')){$this->get_error();return
false;}$this->transaction=false;return
true;}function
rollback(){if(!$this->transaction&&isset($_GET["sql"]))return!!$this->query("IF @@TRANCOUNT > 0 ROLLBACK");if($this->transaction&&!$this->transaction_command("ROLLBACK",'sqlsrv_rollback')){$this->get_error();return
false;}$this->transaction=false;return
true;}}class
Result{var$num_rows;private$result,$offset=0,$fields;function
__construct($H){$this->result=$H;}function
fetch_assoc(){return
sqlsrv_fetch_array($this->result,SQLSRV_FETCH_ASSOC);}function
fetch_row(){return
sqlsrv_fetch_array($this->result,SQLSRV_FETCH_NUMERIC);}function
fetch_field(){if(!$this->fields)$this->fields=sqlsrv_field_metadata($this->result);$Qn=[-155=>"datetimeoffset","time",-152=>"xml","varbinary","sql_variant",-11=>"uniqueidentifier","ntext","nvarchar","nchar","bit","tinyint","bigint","image","varbinary","binary","text",1=>"char","numeric","decimal","int","smallint","float","real","float",12=>"varchar",91=>"date","time","datetime",];$n=$this->fields[$this->offset++];$I=new
\stdClass;$I->name=$n["Name"];$I->native_type=idx($Qn,$n["Type"],"");return$I;}}function
last_id($H){return(string)get_val("SELECT SCOPE_IDENTITY()");}function
explain(Db$g,$G){$g->query("SET SHOWPLAN_ALL ON");$I=$g->query($G);$g->query("SET SHOWPLAN_ALL OFF");return$I;}}else{abstract
class
MssqlDb
extends
PdoDb{function
quote($Q){return
unicode_prefix($Q).parent::quote($Q);}function
select_db($wc){return$this->query(use_sql($wc));}function
lastInsertId(){return$this->pdo->lastInsertId();}function
inTransaction(){return
parent::inTransaction()||(isset($_GET["sql"])&&get_val("SELECT @@TRANCOUNT"));}function
rollback(){return(parent::inTransaction()||!isset($_GET["sql"])?parent::rollback():!!$this->query("IF @@TRANCOUNT > 0 ROLLBACK"));}function
warnings(){$H=$this->multi;if(!is_object($H))return[];$m=$H->errorInfo();return[(string)$m[2]];}}function
last_id($H){return
connection()->lastInsertId();}function
explain(Db$g,$G){}if(extension_loaded("pdo_sqlsrv")){class
Db
extends
MssqlDb{var$extension="PDO_SQLSRV";var$timeout=0;private$query_timeout=0;function
attach(array$N,$V,#[\SensitiveParameter]
$E){$Sj=$N["port"];$jd="sqlsrv:Server=$N[host]".($Sj?",$Sj":"").(isset($_GET["sql"])&&!self::$instance?";MultipleActiveResultSets=0":"");$sm=adminer()->connectSsl();foreach(["Encrypt","TrustServerCertificate"]as$x){if(isset($sm[$x]))$jd
.=";$x=".($sm[$x]?1:0);}return$this->dsn($jd,$V,$E,[\PDO::SQLSRV_ATTR_DIRECT_QUERY=>true]);}function
query($G,$Rn=false){if(!$this->timeout)return
parent::query($G,$Rn);$this->pdo->setAttribute(\PDO::SQLSRV_ATTR_QUERY_TIMEOUT,$this->timeout);$this->timeout=0;$I=parent::query($G,$Rn);$this->pdo->setAttribute(\PDO::SQLSRV_ATTR_QUERY_TIMEOUT,$this->query_timeout);return$I;}function
timeout($Kh){$this->query_timeout=(int)ceil($Kh/1000);return$this->pdo->setAttribute(\PDO::SQLSRV_ATTR_QUERY_TIMEOUT,$this->query_timeout);}}}elseif(extension_loaded("pdo_dblib")){class
Db
extends
MssqlDb{var$extension="PDO_DBLIB";function
attach(array$N,$V,#[\SensitiveParameter]
$E){$Sj=$N["port"];$am=$N["socket"];$Ri=[1001=>0,1002=>true,];$I=$this->dsn("dblib:charset=utf8;host=$N[host]".($Sj!=""?";port=$Sj":($am!=""?";unix_socket=$am":"")),$V,$E,$Ri);if(!$I){$this->query("SET ANSI_NULLS, QUOTED_IDENTIFIER, CONCAT_NULL_YIELDS_NULL, ANSI_WARNINGS, ANSI_PADDING ON");$this->server_info=get_val("SELECT CAST(SERVERPROPERTY('ProductVersion') AS varchar(20))",0,$this);}return$I;}}}}class
Driver
extends
SqlDriver{static$extensions=["SQLSRV","PDO_SQLSRV","PDO_DBLIB"];static$jush="mssql";static$serverSocket=true;var$insertFunctions=["date|time"=>"getdate"];var$editFunctions=["int|decimal|real|float|money|datetime"=>"+/-","char|text"=>"+",];var$functions=["len","lower","round","upper"];var$grouping=["avg","count","count distinct","max","min","sum"];var$generated=["PERSISTED","VIRTUAL"];var$onActions="NO ACTION|CASCADE|SET NULL|SET DEFAULT";var$inout="|OUTPUT";function
operators($Km){return["=","<",">","<=",">=","!=","LIKE","LIKE %%","IN","BETWEEN","IS NULL","NOT LIKE","NOT IN","IS NOT NULL"];}static
function
connect($N,$V,#[\SensitiveParameter]
$E){if($N=="")$N="localhost:1433";return
parent::connect($N,$V,$E);}function
select($R,array$M,array$Z,array$Oe,array$C=[],$z=1,$D=0,$hk=false){if($D&&!$C)$C=["(SELECT NULL)"];return
parent::select($R,$M,$Z,$Oe,$C,$z,$D,$hk);}function
__construct(Db$g){parent::__construct($g);$this->types=['Numbers'=>["tinyint"=>3,"smallint"=>5,"int"=>10,"bigint"=>20,"bit"=>1,"decimal"=>0,"numeric"=>0,"real"=>12,"float"=>53,"smallmoney"=>10,"money"=>20,"vector"=>0,],'Date and time'=>["date"=>10,"smalldatetime"=>19,"datetime"=>23,"datetime2"=>19,"time"=>8,"datetimeoffset"=>26],'Strings'=>["char"=>8000,"varchar"=>8000,"text"=>2147483647,"nchar"=>4000,"nvarchar"=>4000,"ntext"=>1073741823,"uniqueidentifier"=>36,"xml"=>2147483647,"json"=>2147483647,"sql_variant"=>8000,"hierarchyid"=>892,],'Binary'=>["binary"=>8000,"varbinary"=>8000,"image"=>2147483647],'Geometry'=>["geometry"=>0,"geography"=>0],];}function
types(){$Xn=$this->unknownTypes();return
parent::types()+array_fill_keys($Xn,0);}function
structuredTypes(){$Xn=$this->unknownTypes();return
array_merge(parent::structuredTypes(),$Xn);}private
function
unknownTypes(){static$I;if($I===null){$I=[];$Qn=array_flip(get_vals("SELECT name FROM sys.types WHERE is_user_defined = 0 ORDER BY name"));if($Qn){foreach($this->types
as$Oe=>$Re){foreach($Re
as$U=>$y){if(isset($Qn[$U]))unset($Qn[$U]);else
unset($this->types[$Oe][$U]);}if(!$this->types[$Oe])unset($this->types[$Oe]);}$I=array_keys($Qn);}}return$I;}function
typeName(\stdClass$n){return
idx((array)$n,'sqlsrv:decl_type',parent::typeName($n));}function
insertUpdate($R,array$K,array$fk){$o=fields($R);$co=[];$Z=[];$O=reset($K);$e="c".implode(", c",range(1,count($O)));$eb=0;$Uf=[];foreach($O
as$x=>$X){$eb++;$B=idf_unescape($x);if(!$o[$B]["auto_increment"])$Uf[$x]="c$eb";if(isset($fk[$B]))$Z[]="$x = c$eb";else$co[]="$x = c$eb";}$xo=[];foreach($K
as$O)$xo[]="(".implode(", ",$O).")";if($Z){$xf=queries("SET IDENTITY_INSERT ".table($R)." ON");$I=queries("MERGE ".table($R)." USING (VALUES\n\t".implode(",\n\t",$xo)."\n) AS source ($e) ON ".implode(" AND ",$Z).($co?"\nWHEN MATCHED THEN UPDATE SET ".implode(", ",$co):"")."\nWHEN NOT MATCHED THEN INSERT (".implode(", ",array_keys($xf?$O:$Uf)).") VALUES (".($xf?$e:implode(", ",$Uf)).");");if($xf)queries("SET IDENTITY_INSERT ".table($R)." OFF");}else$I=queries("INSERT INTO ".table($R)." (".implode(", ",array_keys($O)).") VALUES\n".implode(",\n",$xo));return$I;}function
begin(){remember_query("BEGIN TRANSACTION");return$this->conn->begin();}function
slowQuery($G,$nn){if($this->conn->extension!="PDO_DBLIB"){$this->conn->timeout=$nn;return$G;}}function
convertSearch($u,array$X,array$n){return
convert_field($n)?:(preg_match('~^(bit|n?text|xml|json|vector|uniqueidentifier|sql_variant|hierarchyid|geography|geometry)$~',$n["type"])?"CAST($u AS nvarchar(max))":$u);}function
quoteBinary($jl){return"0x".bin2hex($jl);}function
warnings(){$I=[];foreach($this->conn->warnings()as$th){$th=trim(preg_replace('~^(\[[^]]+])+~','',$th));if($th!="")$I[]=$th;}return
nl_br(h(implode("\n",$I)));}function
tableHelp($B,$jg=false){$Rg=["sys"=>"catalog-views/sys-","INFORMATION_SCHEMA"=>"information-schema-views/",];$_=$Rg[get_schema()];if($_)return"relational-databases/system-$_".preg_replace('~_~','-',strtolower($B))."-transact-sql";}function
isSystem($k,$L=""){return($L!=""?information_schema($k,$L)||preg_match('~^(guest|db_(owner|accessadmin|securityadmin|ddladmin|backupoperator|(deny)?data(reader|writer)))$~',$L):in_array($k,["master","tempdb","model","msdb"]));}}function
unicode_prefix($Q){return(strlen($Q)!=utf8_length($Q)?"N":"");}function
idf_escape($u){return"[".str_replace("]","]]",$u)."]";}function
table($u){return($_GET["ns"]!=""?idf_escape($_GET["ns"]).".":"").idf_escape($u);}function
get_databases($se){return
get_vals("SELECT name FROM sys.databases WHERE name NOT IN ('master', 'tempdb', 'model', 'msdb')");}function
limit($G,$Z,$z,$xi=0,$Cl=" "){return($xi?" $G$Z$Cl"."OFFSET $xi ROWS FETCH NEXT $z ROWS ONLY":($z?" TOP ($z)":"")." $G$Z");}function
limit1($R,$G,$Z,$Cl="\n"){return
limit($G,$Z,1,0,$Cl);}function
db_collation($k,array$Ib){static$I;if($I===null)$I=get_key_vals("SELECT name, collation_name FROM sys.databases");return$I[$k];}function
logged_user(){return
get_val("SELECT SUSER_NAME()");}function
tables_list(){return
get_key_vals("SELECT name, type_desc FROM sys.all_objects WHERE schema_id = SCHEMA_ID(".q(get_schema()).") AND type IN ('S', 'U', 'V') ORDER BY name");}function
count_tables(array$j){$I=[];foreach($j
as$k){connection()->select_db($k);$I[$k]=get_val("SELECT COUNT(*) FROM INFORMATION_SCHEMA.TABLES");}return$I;}function
table_status($B="",$Yd=false){$I=[];$Yl=[];foreach(($Yd?[]:get_rows("SELECT object_id, SUM(CASE WHEN index_id < 2 THEN row_count ELSE 0 END) AS [Rows],
SUM(CASE WHEN index_id < 2 THEN used_page_count ELSE 0 END) * 8192 AS Data_length,
SUM(CASE WHEN index_id > 1 THEN used_page_count ELSE 0 END) * 8192 AS Index_length,
SUM(reserved_page_count - used_page_count) * 8192 AS Data_free
FROM sys.dm_db_partition_stats".($B!=""?"
WHERE object_id = OBJECT_ID(".q(table($B)).")":"")."
GROUP BY object_id",null,""))as$J){$ri=$J["object_id"];unset($J["object_id"]);$Yl[$ri]=$J;}foreach(get_rows("SELECT ao.object_id, ao.name AS Name, ao.type_desc AS Engine,
	(SELECT cast(value as varchar(max)) FROM fn_listextendedproperty('MS_Description', 'SCHEMA', schema_name(schema_id), 'TABLE', ao.name, null, null)) AS Comment,
	CASE WHEN EXISTS (SELECT 1 FROM sys.indexes i WHERE i.object_id = ao.object_id AND i.is_disabled = 1) THEN 1 END AS invalid_index
FROM sys.all_objects AS ao
WHERE schema_id = SCHEMA_ID(".q(get_schema()).") AND type IN ('S', 'U', 'V') ".($B!=""?"AND name = ".q($B):"ORDER BY name"))as$J){$ri=$J["object_id"];unset($J["object_id"]);$I[$J["Name"]]=$J+idx($Yl,$ri,[]);}return$I;}function
is_view(array$S){return$S["Engine"]=="VIEW";}function
fk_support(array$S){return
true;}function
type_length($U,array$J){return(preg_match("~char|binary~",$U)?($J["max_length"]==-1?"max":intval($J["max_length"])/($U[0]=='n'?2:1)):($U=="decimal"?"$J[precision],$J[scale]":(preg_match('~^(datetime2|datetimeoffset|time)$~',$U)?$J["scale"]:($U=="vector"?(intval($J["max_length"])-8)/4:""))));}function
fields($R){$Pb=get_key_vals("SELECT objname, cast(value as varchar(max)) FROM fn_listextendedproperty('MS_DESCRIPTION', 'schema', ".q(get_schema()).", 'table', ".q($R).", 'column', NULL)");$I=[];$Lm=get_val("SELECT object_id FROM sys.all_objects WHERE schema_id = SCHEMA_ID(".q(get_schema()).") AND type IN ('S', 'U', 'V') AND name = ".q($R));foreach(get_rows("SELECT c.max_length, c.precision, c.scale, c.name, c.is_nullable, c.is_identity, c.collation_name,
	COALESCE(bt.name, t.name) type, d.definition [default], d.name default_constraint, i.is_primary_key
FROM sys.all_columns c
JOIN sys.types t ON c.user_type_id = t.user_type_id
LEFT JOIN sys.types bt ON t.system_type_id = bt.user_type_id AND t.is_user_defined = 1
LEFT JOIN sys.default_constraints d ON c.default_object_id = d.object_id
LEFT JOIN sys.index_columns ic ON c.object_id = ic.object_id AND c.column_id = ic.column_id
LEFT JOIN sys.indexes i ON ic.object_id = i.object_id AND ic.index_id = i.index_id
WHERE c.object_id = ".q($Lm))as$J){$U=$J["type"];$y=type_length($U,$J);$l=$J["default"];$Dc=false;if(preg_match("~^\\(N?('(?:[^']|'')*')\\)$~s",$l,$A))$l=idf_unescape($A[1]);elseif(preg_match('~^\(\(([-+]?[\d.]+)\)\)$~',$l,$A))$l=$A[1];elseif($l!==null){$l=preg_replace('~^\((.*)\)$~s','\1',$l);$Dc=true;}$I[$J["name"]]=["field"=>$J["name"],"full_type"=>$U.($y!=""?"($y)":""),"type"=>$U,"length"=>$y,"default"=>$l,"default_sql"=>$Dc,"default_constraint"=>$J["default_constraint"],"null"=>$J["is_nullable"],"auto_increment"=>$J["is_identity"],"collation"=>$J["collation_name"],"privileges"=>($U=="timestamp"?["select"=>1,"where"=>1,"order"=>1]:["insert"=>1,"select"=>1,"update"=>1,"where"=>1,"order"=>1]),"primary"=>$J["is_primary_key"],"comment"=>$Pb[$J["name"]],];}foreach(get_rows("SELECT * FROM sys.computed_columns WHERE object_id = ".q($Lm))as$J){$I[$J["name"]]["generated"]=($J["is_persisted"]?"PERSISTED":"VIRTUAL");$I[$J["name"]]["default"]=$J["definition"];}return$I;}function
indexes($R,$h=null){$I=[];foreach(get_rows("SELECT i.name, key_ordinal, is_unique, is_primary_key, is_disabled, c.name AS column_name, is_descending_key
FROM sys.indexes i
INNER JOIN sys.index_columns ic ON i.object_id = ic.object_id AND i.index_id = ic.index_id
INNER JOIN sys.columns c ON ic.object_id = c.object_id AND ic.column_id = c.column_id
WHERE OBJECT_NAME(i.object_id) = ".q($R),$h)as$J){$B=$J["name"];$I[$B]["type"]=($J["is_primary_key"]?"PRIMARY":($J["is_unique"]?"UNIQUE":"INDEX"));$I[$B]["lengths"]=[];$I[$B]["invalid"]=!!$J["is_disabled"];$I[$B]["columns"][$J["key_ordinal"]]=$J["column_name"];$I[$B]["descs"][$J["key_ordinal"]]=($J["is_descending_key"]?'1':null);}return$I;}function
view($B){return["select"=>preg_replace('~^(?:[^[]|\[[^]]*])*\s+AS\s+~isU','',get_val("SELECT VIEW_DEFINITION FROM INFORMATION_SCHEMA.VIEWS WHERE TABLE_SCHEMA = SCHEMA_NAME() AND TABLE_NAME = ".q($B)))];}function
collations(){$I=[];foreach(get_vals("SELECT name FROM fn_helpcollations()")as$Hb)$I[preg_replace('~_.*~','',$Hb)][]=$Hb;return$I;}function
information_schema($k,$L=""){return
in_array($L!=""?$L:get_schema(),["INFORMATION_SCHEMA","sys"]);}function
error(){return
nl_br(h(preg_replace('~^(\[[^]]*])+~m','',connection()->error)));}function
create_database($k,$Hb){return
queries("CREATE DATABASE ".idf_escape($k).(preg_match('~^[a-z0-9_]+$~i',$Hb)?" COLLATE $Hb":""));}function
drop_databases(array$j){return!!queries("DROP DATABASE ".implode(", ",array_map('Adminer\idf_escape',$j)));}function
rename_database($B,$Hb){if(preg_match('~^[a-z0-9_]+$~i',$Hb))queries("ALTER DATABASE ".idf_escape(DB)." COLLATE $Hb");queries("ALTER DATABASE ".idf_escape(DB)." MODIFY NAME = ".idf_escape($B));return
true;}function
auto_increment(){return" IDENTITY".($_POST["Auto_increment"]!=""?"(".number($_POST["Auto_increment"]).",1)":"")." PRIMARY KEY";}function
alter_table($R,$B,array$o,array$ue,$f,$xd,$Hb,$La,$Aj){$b=[];$Pb=[];$cj=fields($R);foreach($o
as$n){$d=idf_escape($n[0]);$X=$n[1];if(!$X)$b["DROP"][]=" COLUMN $d";else{$aj=idx($cj[$n[0]],"comment");if($X[5]!=($aj!=""?" COMMENT ".q($aj):""))$Pb[idf_unescape($X[0])]=[$aj!="",substr($X[5],9)];unset($X[5]);if(preg_match('~ AS ~',$X[3]))unset($X[1],$X[2]);if($n[0]=="")$b["ADD"][]="\n  ".implode("",$X).($R==""?str_replace(" FOREIGN KEY ($X[0])","",$ue[$X[0]]):"");else{$l=$X[3];unset($X[3]);unset($X[6]);if($d!=$X[0])queries("EXEC sp_rename ".q(table($R).".$d").", ".q(idf_unescape($X[0])).", 'COLUMN'");$b["ALTER COLUMN ".implode("",$X)][]="";$bj=$cj[$n[0]];if(default_value($bj)!=$l){if($bj["default"]!==null)$b["DROP"][]=" ".idf_escape($bj["default_constraint"]);if($l)$b["ADD"][]="\n $l FOR $d";}}}}if($R==""){$ka=(array)$b["ADD"];foreach($ue
as$x=>$X){if(!is_string($x))$ka[]="\n$X";}if(!queries("CREATE TABLE ".table($B)." (".implode(",",$ka)."\n)"))return
false;}else{if($R!=$B)queries("EXEC sp_rename ".q(table($R)).", ".q($B));if($ue)$b[""]=$ue;foreach($b
as$x=>$X){if(!queries("ALTER TABLE ".table($B)." $x".implode(",",$X)))return
false;}}$ok="@name = N'MS_Description', @level0type = N'Schema', @level0name = ".q(get_schema()).", @level1type = N'Table', @level1name = ".q($B);foreach($Pb
as$x=>$X){list($ed,$Nb)=$X;$pk="$ok, @level2type = N'Column', @level2name = ".q($x);if($ed)queries("EXEC sp_dropextendedproperty $pk");if($Nb!="")queries("EXEC sp_addextendedproperty $pk, @value = $Nb");}if($f!==null){if(idx(table_status1($B),"Comment")!="")queries("EXEC sp_dropextendedproperty $ok");if($f!="")queries("EXEC sp_addextendedproperty $ok, @value = ".q($f));}return
true;}function
alter_indexes($R,$b){$v=[];$ed=[];$sk=[];foreach($b
as$X){if($X[2]=="DROP"){if($X[0]=="PRIMARY"||($X[0]=="UNIQUE"&&get_val("SELECT is_unique_constraint FROM sys.indexes WHERE object_id = OBJECT_ID(".q(table($R)).") AND name = ".q($X[1]))))$ed[]=idf_escape($X[1]);else$v[]=idf_escape($X[1])." ON ".table($R);}else$sk[]=($X[0]!="PRIMARY"?"CREATE $X[0] ".($X[0]!="INDEX"?"INDEX ":"").idf_escape($X[1]!=""?$X[1]:uniqid($R."_"))." ON ".table($R):"ALTER TABLE ".table($R)." ADD PRIMARY KEY")." (".implode(", ",$X[2]).")";}if($ed)array_unshift($sk,"ALTER TABLE ".table($R)." DROP ".implode(", ",$ed));if($v)array_unshift($sk,"DROP INDEX ".implode(", ",$v));foreach($sk
as$G){if(!queries($G))return
false;}return
true;}function
found_rows(array$S,array$Z){}function
foreign_keys($R){$I=[];$Hi=["CASCADE","NO ACTION","SET NULL","SET DEFAULT"];$L=get_schema();foreach(get_rows("EXEC sp_fkeys @fktable_name = ".q($R).", @fktable_owner = ".q($L))as$J){$q=&$I[$J["FK_NAME"]];$q["db"]=($J["PKTABLE_QUALIFIER"]==DB?"":$J["PKTABLE_QUALIFIER"]);$q["ns"]=($J["PKTABLE_OWNER"]==$L?"":$J["PKTABLE_OWNER"]);$q["table"]=$J["PKTABLE_NAME"];$q["on_update"]=$Hi[$J["UPDATE_RULE"]];$q["on_delete"]=$Hi[$J["DELETE_RULE"]];$q["source"][]=$J["FKCOLUMN_NAME"];$q["target"][]=$J["PKCOLUMN_NAME"];}return$I;}function
truncate_tables(array$T){return
apply_queries("TRUNCATE TABLE",$T);}function
drop_views(array$Bo){return
queries("DROP VIEW ".implode(", ",array_map('Adminer\table',$Bo)));}function
drop_tables(array$T){return
queries("DROP TABLE ".implode(", ",array_map('Adminer\table',$T)));}function
move_tables(array$T,array$Bo,$cn){return
apply_queries("ALTER SCHEMA ".idf_escape($cn)." TRANSFER",array_merge($T,$Bo));}function
trigger($B,$R){if($B=="")return[];$K=get_rows("SELECT s.name [Trigger],
CASE WHEN OBJECTPROPERTY(s.id, 'ExecIsInsertTrigger') = 1 THEN 'INSERT'
	WHEN OBJECTPROPERTY(s.id, 'ExecIsUpdateTrigger') = 1 THEN 'UPDATE'
	WHEN OBJECTPROPERTY(s.id, 'ExecIsDeleteTrigger') = 1 THEN 'DELETE' END [Event],
CASE WHEN OBJECTPROPERTY(s.id, 'ExecIsInsteadOfTrigger') = 1 THEN 'INSTEAD OF' ELSE 'AFTER' END [Timing],
c.text
FROM sysobjects s
JOIN syscomments c ON s.id = c.id
WHERE s.xtype = 'TR' AND s.name = ".q($B));$I=reset($K);if($I)$I["Statement"]=preg_replace('~^.+\s+AS\s+~isU','',$I["text"]);return($I?:[]);}function
triggers($R){$I=[];foreach(get_rows("SELECT sys1.name,
CASE WHEN OBJECTPROPERTY(sys1.id, 'ExecIsInsertTrigger') = 1 THEN 'INSERT'
	WHEN OBJECTPROPERTY(sys1.id, 'ExecIsUpdateTrigger') = 1 THEN 'UPDATE'
	WHEN OBJECTPROPERTY(sys1.id, 'ExecIsDeleteTrigger') = 1 THEN 'DELETE' END [Event],
CASE WHEN OBJECTPROPERTY(sys1.id, 'ExecIsInsteadOfTrigger') = 1 THEN 'INSTEAD OF' ELSE 'AFTER' END [Timing]
FROM sysobjects sys1
JOIN sysobjects sys2 ON sys1.parent_obj = sys2.id
WHERE sys1.xtype = 'TR' AND sys2.name = ".q($R))as$J)$I[$J["name"]]=[$J["Timing"],$J["Event"]];return$I;}function
trigger_options(){return["Timing"=>["AFTER","INSTEAD OF"],"Event"=>["INSERT","UPDATE","DELETE"],"Type"=>["AS"],];}function
routine($B,$U){$Gc=get_val("SELECT m.definition
FROM sys.objects o
JOIN sys.sql_modules m ON m.object_id = o.object_id
WHERE o.schema_id = SCHEMA_ID(".q(get_schema()).") AND o.name = ".q($B)." AND o.type = ".q($U=="PROCEDURE"?"P":"FN"));if(!$Gc)return[];preg_match('~^((?:[^[]|\[[^]]*])*\s+AS\s+)(?=\S)(.*)\z~isU',$Gc,$A);$gf=$A[1];$I=["definition"=>$A[2],"fields"=>[]];foreach(get_rows("SELECT p.name, TYPE_NAME(p.user_type_id) [type], p.max_length, p.precision, p.scale, p.is_output
FROM sys.parameters p
JOIN sys.objects o ON p.object_id = o.object_id
WHERE o.schema_id = SCHEMA_ID(".q(get_schema()).") AND o.name = ".q($B)."
ORDER BY p.parameter_id")as$J){$ee=$J["type"];$y=type_length($ee,$J);$n=["field"=>preg_replace('~^@~','',$J["name"]),"type"=>$ee,"length"=>$y,"full_type"=>$ee.($y!=""?"($y)":""),"null"=>true,"inout"=>($J["is_output"]?"OUTPUT":""),"default"=>($J["name"]!=""&&preg_match('~'.preg_quote($J["name"],"~").'\s(?:[^=,(\'@]|\([^)]*\))*=\s*(N?\'(?:[^\']|\'\')*+\'|[-+]?[\w.]+)~i',$gf,$A)?$A[1]:null),];if($n["field"]=="")$I["returns"]=$n;else$I["fields"][]=$n;}return$I;}function
routines(){return
get_rows("SELECT o.name SPECIFIC_NAME, o.name ROUTINE_NAME,
	CASE o.type WHEN 'P' THEN 'PROCEDURE' ELSE 'FUNCTION' END ROUTINE_TYPE, TYPE_NAME(p.user_type_id) DTD_IDENTIFIER
FROM sys.objects o
LEFT JOIN sys.parameters p ON o.object_id = p.object_id AND p.parameter_id = 0
WHERE o.schema_id = SCHEMA_ID(".q(get_schema()).") AND o.type IN ('P', 'FN')
ORDER BY o.name");}function
routine_languages(){return[];}function
routine_options($al){return[];}function
routine_id($B,array$J){return
table($B);}function
schemas(){return
get_vals("SELECT name FROM sys.schemas");}function
get_schema(){if($_GET["ns"]!="")return$_GET["ns"];return
get_val("SELECT SCHEMA_NAME()");}function
set_schema($L,$h=null){$_GET["ns"]=$L;return!!get_val("SELECT 1 FROM sys.schemas WHERE name = ".q($L),0,$h);}function
schema_comment($L){return(string)get_val("SELECT CAST(value AS nvarchar(max)) FROM fn_listextendedproperty('MS_Description', 'SCHEMA', ".q($L).", NULL, NULL, NULL, NULL)");}function
set_schema_comment($L,$f){$ok="@name = N'MS_Description', @level0type = N'Schema', @level0name = ".q($L);return(schema_comment($L)==""||queries("EXEC sp_dropextendedproperty $ok"))&&($f==""||queries("EXEC sp_addextendedproperty $ok, @value = ".q($f)));}function
create_sql($R,$La,$Am){$P=table_status1($R);if(is_view($P)){$Ao=view($R);return"CREATE VIEW ".table($R)." AS $Ao[select]";}$ok="EXEC sp_addextendedproperty @name = N'MS_Description', @level0type = N'Schema', @level0name = ".q(get_schema()).", @level1type = N'Table', @level1name = ".q($R);$Pb=($P["Comment"]!=""?";\n\n$ok, @value = ".q($P["Comment"]):"");$o=[];$fk=false;foreach(fields($R)as$B=>$n){$X=process_field($n,$n);if($X[6])$fk=true;unset($X[5]);if($n["generated"])unset($X[1],$X[2]);$o[]=implode("",$X);if($n["comment"]!="")$Pb
.=";\n\n$ok, @level2type = N'Column', @level2name = ".q($B).", @value = ".q($n["comment"]);}foreach(indexes($R)as$B=>$v){if(!$fk||$v["type"]!="PRIMARY"){$e=[];foreach($v["columns"]as$x=>$X)$e[]=idf_escape($X).($v["descs"][$x]?" DESC":"");$B=idf_escape($B);$o[]=($v["type"]=="INDEX"?"INDEX $B":"CONSTRAINT $B ".($v["type"]=="UNIQUE"?"UNIQUE":"PRIMARY KEY"))." (".implode(", ",$e).")";}}foreach(driver()->checkConstraints($R)as$B=>$sb)$o[]="CONSTRAINT ".idf_escape($B)." CHECK ($sb)";return"CREATE TABLE ".table($R)." (\n\t".implode(",\n\t",$o)."\n)$Pb";}function
foreign_keys_sql($R){$o=[];foreach(foreign_keys($R)as$ue)$o[]=ltrim(format_foreign_key($ue));return($o?"ALTER TABLE ".table($R)." ADD\n\t".implode(",\n\t",$o).";\n\n":"");}function
truncate_sql($R){return"TRUNCATE TABLE ".table($R);}function
use_sql($wc,$Am=""){return"USE ".idf_escape($wc);}function
use_schema_sql($L,$Am){$B=idf_escape($L);$i="EXEC(".q("CREATE SCHEMA $B").")";$f=schema_comment($L);if($f!="")$i="BEGIN\n$i\nEXEC sp_addextendedproperty @name = N'MS_Description', @level0type = N'Schema', @level0name = ".q($L).", @value = ".q($f)."\nEND";return($Am=="DROP+CREATE"?"DROP SCHEMA IF EXISTS $B;\n":"")."IF SCHEMA_ID(".q($L).") IS NULL $i";}function
trigger_sql($R){$I="";foreach(triggers($R)as$B=>$Fn)$I
.=create_trigger(" ON ".table($R),trigger($B,$R)).";";return$I;}function
convert_field(array$n){if($n["type"]=="timestamp")return"CONVERT(varchar(18), CONVERT(binary(8), ".idf_escape($n["field"])."), 1)";}function
unconvert_field(array$n,$I){return($n["type"]=="timestamp"?"CONVERT(binary(8), $I, 1)":$I);}function
support($Zd){return
preg_match('~^(check|comment|columns|database|drop_col|dump|fast_status|indexes|descidx|procedure|routine|routine_default|scheme|sql|table|transaction_ddl|trigger|view|view_trigger)$~',$Zd);}}add_driver("oracle","Oracle");if(isset($_GET["oracle"])){define('Adminer\DRIVER',"oracle");function
easy_connect(array$N){return
url_host($N["host"]).($N["port"]!=""?":$N[port]":"").$N["path"];}if(extension_loaded("oci8")&&$_GET["ext"]!="pdo"){class
Db
extends
SqlDb{var$extension="OCI8";var$error_offset=0;var$timeout=0;private$link,$transaction=false;private$query_timeout=0;function
attach(array$N,$V,#[\SensitiveParameter]
$E){$this->link=@oci_new_connect($V,$E,easy_connect($N),"AL32UTF8");if($this->link){$this->server_info=oci_server_version($this->link);return'';}$m=oci_error();return($m?$m["message"]:'Unknown error.');}function
quote($Q){return"'".str_replace("'","''",$Q)."'";}function
select_db($wc){return$this->query("ALTER SESSION SET CURRENT_SCHEMA = ".idf_escape($wc));}function
query($G,$Rn=false){$H=oci_parse($this->link,$G);$this->error="";$this->error_offset=0;if(!$H){$m=oci_error($this->link);$this->errno=$m["code"];$this->error=$m["message"];return
false;}$nn=$this->timeout;$vk=$this->query_timeout;if($nn){$this->timeout=0;$this->timeout(1000*$nn);}$Ed=[];$I=adminer()->executeQuery($G,function()use($H,&$Ed){$Ed=php_errors(function()use($H,&$I){$I=oci_execute($H,($this->transaction?OCI_NO_AUTO_COMMIT:OCI_COMMIT_ON_SUCCESS));});return$I;});if($nn)$this->timeout($vk);if($Ed)$this->error=end($Ed);if(!$I){$m=oci_error($H);$this->error_offset=($m?$m["offset"]:0);}if($I){if(oci_num_fields($H))return
new
Result($H);$this->affected_rows=oci_num_rows($H);oci_free_statement($H);}return$I;}function
timeout($Kh){$this->query_timeout=$Kh;return
function_exists('oci_set_call_timeout')&&oci_set_call_timeout($this->link,$Kh);}function
inTransaction(){return$this->transaction;}function
begin(){$this->transaction=true;return
true;}function
commit(){return$this->end_transaction($this->transaction_command("COMMIT",'oci_commit'));}function
rollback(){return$this->end_transaction($this->transaction_command("ROLLBACK",'oci_rollback'));}private
function
transaction_command($G,$r){return
adminer()->executeQuery($G,function()use($r){return@$r($this->link);});}private
function
end_transaction($I){$this->transaction=false;if(!$I){$m=oci_error($this->link);$this->errno=$m["code"];$this->error=$m["message"];}return$I;}}class
Result{var$num_rows;private$result,$offset=1;function
__construct($H){$this->result=$H;}private
function
convert($J){foreach((array)$J
as$x=>$X){if(is_a($X,'OCILob')||is_a($X,'OCI-Lob'))$J[$x]=$X->load();}return$J;}function
fetch_assoc(){return$this->convert(oci_fetch_assoc($this->result));}function
fetch_row(){return$this->convert(oci_fetch_row($this->result));}function
fetch_field(){$d=$this->offset++;$I=new
\stdClass;$I->name=oci_field_name($this->result,$d);$U=oci_field_type($this->result,$d);$I->native_type=idx([100=>"binary_float","binary_double"],$U,$U);return$I;}}}elseif(extension_loaded("pdo_oci")){class
Db
extends
PdoDb{var$extension="PDO_OCI";var$timeout=0;private$query_timeout=0;function
attach(array$N,$V,#[\SensitiveParameter]
$E){return$this->dsn("oci:dbname=//".easy_connect($N).";charset=AL32UTF8",$V,$E);}function
select_db($wc){return$this->query("ALTER SESSION SET CURRENT_SCHEMA = ".idf_escape($wc));}function
query($G,$Rn=false){$nn=$this->timeout;if(!$nn)return
parent::query($G,$Rn);$vk=$this->query_timeout;$this->timeout=0;$this->timeout(1000*$nn);$I=parent::query($G,$Rn);$this->timeout($vk);return$I;}function
timeout($Kh){$this->query_timeout=$Kh;return$this->pdo->setAttribute(1004,$Kh);}}}class
Driver
extends
SqlDriver{static$extensions=["OCI8","PDO_OCI"];static$jush="oracle";static$serverPath=true;var$insertFunctions=["date"=>"current_date","timestamp"=>"current_timestamp",];var$editFunctions=["number|float|double"=>"+/-","date|timestamp"=>"+ interval/- interval","char|clob"=>"||",];var$functions=["length","lower","round","upper"];var$grouping=["avg","count","count distinct","max","min","sum"];function
operators($Km){return["=","<",">","<=",">=","!=","LIKE","LIKE %%","IN","BETWEEN","IS NULL","NOT LIKE","NOT IN","IS NOT NULL","SQL"];}static
function
connect($N,$V,#[\SensitiveParameter]
$E){$g=parent::connect($N,$V,$E);if(is_object($g))$g->query("ALTER SESSION SET CURSOR_SHARING = FORCE"." NLS_DATE_FORMAT = 'YYYY-MM-DD HH24:MI:SS'"." NLS_TIMESTAMP_FORMAT = 'YYYY-MM-DD HH24:MI:SS.FF'"." NLS_TIMESTAMP_TZ_FORMAT = 'YYYY-MM-DD HH24:MI:SS.FF TZH:TZM'");return$g;}function
__construct(Db$g){parent::__construct($g);$this->types=['Numbers'=>["number"=>38,"binary_float"=>12,"binary_double"=>21],'Date and time'=>["date"=>19,"timestamp"=>29,"interval year"=>12,"interval day"=>28],'Strings'=>["char"=>2000,"varchar2"=>4000,"nchar"=>2000,"nvarchar2"=>4000,"clob"=>4294967295,"nclob"=>4294967295],'Binary'=>["raw"=>2000,"long raw"=>2147483648,"blob"=>4294967295,"bfile"=>4294967296],'Geometry'=>["sdo_geometry"=>0],];}function
begin(){return$this->conn->begin();}function
slowQuery($G,$nn){$this->conn->timeout=$nn;return$G;}function
convertSearch($u,array$X,array$n){$U=$n["type"];$Jj=strpos($X["op"],"LIKE")!==false;if($U=="xmltype")return"XMLSERIALIZE(CONTENT $u AS VARCHAR2(4000))";if($U=="json")return"JSON_SERIALIZE($u)";if(preg_match('~^(date|timestamp)~',$U))return"TO_CHAR($u, 'YYYY-MM-DD HH24:MI:SS')";if(preg_match('~char~',$U)||(preg_match('~clob~',$U)&&$Jj))return$u;return(!$Jj&&preg_match(number_type(),$U)?$u:"TO_CHAR($u)");}function
quoteBinary($jl){return"HEXTORAW(".q(bin2hex($jl)).")";}function
typeName(\stdClass$n){return
strtolower(parent::typeName($n));}function
hasCStyleEscapes(){return
true;}function
errorLine($G){$xi=(isset($this->conn->error_offset)?$this->conn->error_offset:0);return($xi?substr_count($G,"\n",0,min($xi,strlen($G)))+1:0);}function
tableHelp($B,$jg=false){if(DB=="SYS"){if(preg_match('~^G?V_\$(.+)~',$B,$A))return"refrn/V-$A[1].html";if(preg_match('~^(ALL|DBA|USER)_~',$B))return"refrn/$B.html";}}function
select($R,array$M,array$Z,array$Oe,array$C=[],$z=1,$D=0,$hk=false){if(in_array("*",$M)){$fc=[];$ye=false;foreach(fields($R)as$B=>$n){$Fa=convert_field($n);$ye=($ye||$Fa);$fc[]=($Fa?"$Fa AS ":"").idf_escape($B);}if($ye)$M=$fc;}return
parent::select($R,$M,$Z,$Oe,$C,$z,$D,$hk);}function
allFields(){$I=[];$K=get_rows('SELECT c.table_name "tab", c.column_name "field", c.data_type "type", c.nullable "nullable",
	c.data_precision "precision", c.data_scale "scale", c.char_col_decl_length "char_length"
FROM all_tab_columns c
WHERE '.where_owner("c.owner").'
ORDER BY c.table_name, c.column_id',$this->conn);foreach($K
as$J){$y=($J["precision"]==""&&$J["scale"]!=""?"*":$J["precision"]).",$J[scale]";$J["length"]=(strpos($J["type"],"(")?"":($y==","?$J["char_length"]:$y));$J["type"]=strtolower($J["type"]);$J["null"]=($J["nullable"]=="Y");$I[$J["tab"]][]=$J;}return$I;}}function
idf_escape($u){return'"'.str_replace('"','""',$u).'"';}function
table($u){return
idf_escape($u);}function
get_databases($se){$I=get_vals("SELECT username FROM all_users WHERE oracle_maintained = 'N' ORDER BY 1");return($I?:get_vals("SELECT username FROM all_users ORDER BY 1"));}function
limit($G,$Z,$z,$xi=0,$Cl=" "){return($xi?" * FROM (SELECT t.*, rownum AS rnum FROM (SELECT $G$Z) t WHERE rownum <= ".($z+$xi).") WHERE rnum > $xi":($z?" * FROM (SELECT $G$Z) WHERE rownum <= ".($z+$xi):" $G$Z"));}function
limit1($R,$G,$Z,$Cl="\n"){return" $G$Z";}function
db_collation($k,array$Ib){static$I;if($I===null)$I=get_val("SELECT value FROM nls_database_parameters WHERE parameter = 'NLS_CHARACTERSET'");return$I;}function
logged_user(){return
get_val("SELECT USER FROM DUAL");}function
where_owner($lj="owner"){return"$lj = ".q(DB);}function
views_table($e){return"(SELECT $e FROM all_views WHERE ".where_owner().")";}function
objects_table(){return"(SELECT object_name, DECODE(object_type, 'VIEW', 'view', 'table') object_type FROM all_objects WHERE ".where_owner()." AND object_type IN ('TABLE', 'VIEW'))";}function
tables_list(){return
get_key_vals("SELECT * FROM ".objects_table()." ORDER BY 1");}function
count_tables(array$j){$I=[];foreach($j
as$k)$I[$k]=get_val("SELECT COUNT(*) FROM all_objects WHERE object_type IN ('TABLE', 'VIEW') AND owner = ".q($k));return$I;}function
table_status($B="",$Yd=false){$I=[];$pl=q($B);if($Yd||$B!=""){foreach(get_rows('SELECT object_name "Name", object_type "Engine" FROM '.objects_table().($B!=""?" WHERE object_name = $pl":"").' ORDER BY 1')as$J)$I[$J["Name"]]=$J;return$I;}foreach(get_rows('SELECT t.table_name "Name", \'table\' "Engine", s.bytes "Data_length", i.bytes "Index_length", t.num_rows "Rows"
FROM all_tables t
LEFT JOIN (SELECT segment_name, SUM(bytes) bytes FROM user_segments WHERE segment_type LIKE \'TABLE%\' GROUP BY segment_name) s ON s.segment_name = t.table_name
LEFT JOIN (SELECT i.table_name, SUM(s.bytes) bytes FROM user_indexes i
	JOIN user_segments s ON s.segment_name = i.index_name AND s.segment_type LIKE \'INDEX%\' GROUP BY i.table_name) i ON i.table_name = t.table_name
WHERE '.where_owner("t.owner")."
UNION SELECT view_name, 'view', 0, 0, 0 FROM ".views_table("view_name")."
ORDER BY 1")as$J)$I[$J["Name"]]=$J;foreach(get_vals("SELECT table_name FROM all_indexes ai WHERE ".where_owner("table_owner")." AND (status = 'UNUSABLE'
	OR EXISTS (SELECT 1 FROM all_ind_partitions aip WHERE aip.index_owner = ai.owner AND aip.index_name = ai.index_name AND aip.status = 'UNUSABLE')
	OR EXISTS (SELECT 1 FROM all_ind_subpartitions ais WHERE ais.index_owner = ai.owner AND ais.index_name = ai.index_name AND ais.status = 'UNUSABLE'))")as$R){if($I[$R])$I[$R]["invalid_index"]="1";}return$I;}function
is_view(array$S){return$S["Engine"]=="view";}function
fk_support(array$S){return
true;}function
fields($R){$I=[];$xf=null;$fk=[];foreach(table_constraints($R)as$Yb){if($Yb["type"]=="P")$fk=$Yb["columns"];}foreach(get_rows("SELECT * FROM all_tab_columns WHERE table_name = ".q($R)." AND ".where_owner()." ORDER BY column_id")as$J){$U=$J["DATA_TYPE"];$y=($J["DATA_PRECISION"]==""&&$J["DATA_SCALE"]!=""?"*":$J["DATA_PRECISION"]).",$J[DATA_SCALE]";if($y==","){$y=($U=="RAW"?$J["DATA_LENGTH"]:(preg_match('~CHAR~',$U)?$J["CHAR_COL_DECL_LENGTH"]:""));if($J["CHAR_USED"]=="C"&&preg_match('~^(VARCHAR2|CHAR)$~',$U))$y="$J[CHAR_LENGTH] CHAR";}elseif(strpos($U,"("))$y="";$l=$J["DATA_DEFAULT"];$Dc=false;if($l!==null){$l=rtrim($l);if(preg_match("~^'(?:[^']|'')*'\$~s",$l))$l=idf_unescape($l);elseif(preg_match('~^NULL$~i',$l))$l=null;else$Dc=!is_numeric($l);}if($J["IDENTITY_COLUMN"]=="YES"){if($xf===null)$xf=get_key_vals("SELECT column_name, generation_type FROM all_tab_identity_cols WHERE table_name = ".q($R)." AND ".where_owner());$l="GENERATED ".$xf[$J["COLUMN_NAME"]].($J["DEFAULT_ON_NULL"]=="YES"?" ON NULL":"")." AS IDENTITY";}$kk=["insert"=>1,"select"=>1,"update"=>1,"order"=>1];if($J["DATA_TYPE_OWNER"]==""||$U=="XMLTYPE")$kk["where"]=1;$I[$J["COLUMN_NAME"]]=["field"=>$J["COLUMN_NAME"],"full_type"=>$U.($y?"($y)":""),"type"=>strtolower($U),"length"=>$y,"default"=>$l,"default_sql"=>($Dc&&$J["IDENTITY_COLUMN"]!="YES"),"null"=>($J["NULLABLE"]=="Y"),"auto_increment"=>($J["IDENTITY_COLUMN"]=="YES"),"privileges"=>$kk,"primary"=>in_array($J["COLUMN_NAME"],$fk),];}return$I;}function
table_constraints($R,$h=null){static$hb=[];if(!$h&&isset($hb[$R]))return$hb[$R];$I=[];foreach(get_rows('SELECT c.constraint_name "name", c.constraint_type "type", c.r_owner "r_owner", c.r_constraint_name "r_constraint", c.delete_rule "delete_rule", cc.column_name "column"
FROM all_constraints c
JOIN all_cons_columns cc ON cc.owner = c.owner AND cc.constraint_name = c.constraint_name
WHERE c.constraint_type IN (\'P\', \'U\', \'R\') AND '.where_owner("c.owner")." AND c.table_name = ".q($R).'
ORDER BY cc.position',$h)as$J){$B=$J["name"];$I[$B]["type"]=$J["type"];$I[$B]["r_owner"]=$J["r_owner"];$I[$B]["r_constraint"]=$J["r_constraint"];$I[$B]["delete_rule"]=$J["delete_rule"];$I[$B]["columns"][]=$J["column"];}if(!$h)$hb[$R]=$I;return$I;}function
indexes($R,$h=null){$I=[];$Zb=[];$_j=[];foreach(table_constraints($R,$h)as$B=>$Yb)$Zb[$B]=$Yb["type"];foreach(get_rows("SELECT aic.*, atc.data_default, ai.status, ai.partitioned
FROM all_ind_columns aic
JOIN all_indexes ai ON ai.owner = aic.index_owner AND ai.index_name = aic.index_name
LEFT JOIN all_tab_cols atc ON aic.column_name = atc.column_name AND aic.table_name = atc.table_name AND aic.index_owner = atc.owner
WHERE aic.table_name = ".q($R)." AND ".where_owner("aic.table_owner")."
ORDER BY aic.column_position",$h)as$J){$Jf=$J["INDEX_NAME"];$Lb=$J["DATA_DEFAULT"];$Lb=($Lb?trim($Lb,'"'):$J["COLUMN_NAME"]);$U=idx($Zb,$Jf);$I[$Jf]["type"]=($U=="P"?"PRIMARY":($U=="U"?"UNIQUE":"INDEX"));$I[$Jf]["invalid"]=($J["STATUS"]=="UNUSABLE");$I[$Jf]["columns"][]=$Lb;$I[$Jf]["lengths"][]=($J["CHAR_LENGTH"]&&$J["CHAR_LENGTH"]!=$J["COLUMN_LENGTH"]?$J["CHAR_LENGTH"]:null);$I[$Jf]["descs"][]=($J["DESCEND"]&&$J["DESCEND"]=="DESC"?'1':null);if($J["PARTITIONED"]=="YES")$_j[$Jf]=q($Jf);}if($_j){$Cf=where_owner("index_owner")." AND index_name IN (".implode(", ",$_j).") AND status = 'UNUSABLE'";foreach(get_rows("SELECT index_name FROM all_ind_partitions WHERE $Cf UNION SELECT index_name FROM all_ind_subpartitions WHERE $Cf",$h)as$J)$I[$J["INDEX_NAME"]]["invalid"]=true;}uasort($I,function($ha,$Pa){$C=["PRIMARY"=>0,"UNIQUE"=>1,"INDEX"=>2];return$C[$ha["type"]]-$C[$Pa["type"]];});return$I;}function
view($B){$K=get_rows('SELECT text "select" FROM '.views_table("view_name, text").' WHERE view_name = '.q($B));return($K?$K[0]:[]);}function
collations(){return[];}function
information_schema($k,$L=""){return
in_array($L!=""?$L:$k,["INFORMATION_SCHEMA","SYS","SYSTEM"]);}function
error(){return
h(connection()->error);}function
explain(Db$g,$G){$g->query("EXPLAIN PLAN FOR $G");return$g->query("SELECT * FROM plan_table");}function
found_rows(array$S,array$Z){}function
auto_increment(){return"";}function
alter_table($R,$B,array$o,array$ue,$f,$xd,$Hb,$La,$Aj){$b=$ed=[];$cj=($R?fields($R):[]);foreach($o
as$n){$X=$n[1];if($X&&$n[0]!=""&&idf_escape($n[0])!=$X[0])queries("ALTER TABLE ".table($R)." RENAME COLUMN ".idf_escape($n[0])." TO $X[0]");$bj=$cj[$n[0]];if($X&&$bj){$zi=process_field($bj,$bj);if(array_slice($X,1)==array_slice($zi,1))continue;if($X[2]==$zi[2])$X[2]="";}if($X){list($X[2],$X[3])=[$X[3],$X[2]];$b[]=($R!=""?($n[0]!=""?"MODIFY (":"ADD ("):"  ").implode($X).($R!=""?")":"");}else$ed[]=idf_escape($n[0]);}$b=array_merge($b,$ue);if($R=="")return
queries("CREATE TABLE ".table($B)." (\n".implode(",\n",$b)."\n)");return(!$b||queries("ALTER TABLE ".table($R)."\n".implode("\n",$b)))&&(!$ed||queries("ALTER TABLE ".table($R)." DROP (".implode(", ",$ed).")"))&&($R==$B||queries("ALTER TABLE ".table($R)." RENAME TO ".table($B)));}function
alter_indexes($R,$b){$ed=[];$sk=[];foreach($b
as$X){if($X[0]!="INDEX"){$X[2]=preg_replace('~ DESC$~','',$X[2]);$i=($X[2]=="DROP"?"\nDROP CONSTRAINT ".idf_escape($X[1]):"\nADD".($X[1]!=""?" CONSTRAINT ".idf_escape($X[1]):"")." $X[0] ".($X[0]=="PRIMARY"?"KEY ":"")."(".implode(", ",$X[2]).")");array_unshift($sk,"ALTER TABLE ".table($R).$i);}elseif($X[2]=="DROP")$ed[]=idf_escape($X[1]);else$sk[]="CREATE INDEX ".idf_escape($X[1]!=""?$X[1]:uniqid($R."_"))." ON ".table($R)." (".implode(", ",$X[2]).")";}if($ed)array_unshift($sk,"DROP INDEX ".implode(", ",$ed));foreach($sk
as$G){if(!queries($G))return
false;}return
true;}function
foreign_keys($R){$I=[];$fn=[];foreach(table_constraints($R)as$B=>$Yb){if($Yb["type"]=="R"){$I[$B]=["source"=>$Yb["columns"],"target"=>[],"on_delete"=>$Yb["delete_rule"],"on_update"=>null,];$fn[$B]=[$Yb["r_owner"],$Yb["r_constraint"]];}}if($fn){$Z=[];foreach($fn
as$cn)$Z[]="(owner = ".q($cn[0])." AND constraint_name = ".q($cn[1]).")";foreach(get_rows("SELECT owner, constraint_name, table_name, column_name FROM all_cons_columns WHERE ".implode(" OR ",array_unique($Z))." ORDER BY position")as$J){foreach($fn
as$B=>$cn){if($cn==[$J["OWNER"],$J["CONSTRAINT_NAME"]]){$I[$B]["db"]=($J["OWNER"]==DB?"":$J["OWNER"]);$I[$B]["table"]=$J["TABLE_NAME"];$I[$B]["target"][]=$J["COLUMN_NAME"];}}}}return$I;}function
trigger($B,$R){if($B=="")return[];$K=get_rows('SELECT trigger_name "Trigger", trigger_type "Type", triggering_event "Event", trigger_body "Statement"
FROM all_triggers
WHERE trigger_name = '.q($B)." AND ".where_owner());$I=reset($K);if($I){$U=$I["Type"];$I["Timing"]=(preg_match('~^(BEFORE|AFTER|INSTEAD OF)~',$U,$A)?$A[1]:$U);$I["Type"]=(preg_match('~EACH ROW~',$U)||$U=="INSTEAD OF"?"FOR EACH ROW":"");}return($I?:[]);}function
triggers($R){$I=[];foreach(get_rows("SELECT trigger_name, trigger_type, triggering_event FROM all_triggers WHERE table_name = ".q($R)." AND ".where_owner())as$J)$I[$J["TRIGGER_NAME"]]=[preg_replace('~ (STATEMENT|EACH ROW)$~','',$J["TRIGGER_TYPE"]),$J["TRIGGERING_EVENT"]];return$I;}function
trigger_options(){return["Timing"=>["BEFORE","AFTER","INSTEAD OF"],"Event"=>["INSERT","UPDATE","DELETE","INSERT OR UPDATE","INSERT OR DELETE","UPDATE OR DELETE","INSERT OR UPDATE OR DELETE"],"Type"=>["FOR EACH ROW",""],];}function
truncate_tables(array$T){return
apply_queries("TRUNCATE TABLE",$T);}function
drop_views(array$Bo){return
apply_queries("DROP VIEW",$Bo);}function
drop_tables(array$T){return
apply_queries("DROP TABLE",$T);}function
last_id($H){return"0";}function
create_database($k,$Hb){$I=queries("CREATE USER ".idf_escape($k)." NO AUTHENTICATION");return($I?queries("GRANT UNLIMITED TABLESPACE TO ".idf_escape($k)):$I);}function
drop_databases(array$j){$I=true;foreach($j
as$k)$I=!!queries("DROP USER ".idf_escape($k)." CASCADE")&&$I;return$I;}function
rename_database($B,$Hb){return!!queries("ALTER USER ".idf_escape(DB)." RENAME TO ".idf_escape($B));}function
show_variables(){return
get_rows('SELECT name, display_value FROM v$parameter');}function
show_status(){$I=[];$K=get_rows('SELECT * FROM v$instance');foreach(reset($K)as$x=>$X)$I[]=[$x,$X];return$I;}function
process_list(){return
get_rows('SELECT
	sess.process AS "process",
	sess.username AS "user",
	sess.schemaname AS "schema",
	sess.status AS "status",
	sess.wait_class AS "wait_class",
	sess.seconds_in_wait AS "seconds_in_wait",
	sql.sql_text AS "sql_text",
	sess.machine AS "machine",
	sess.port AS "port"
FROM v$session sess
LEFT JOIN v$sql sql ON sql.sql_id = sess.sql_id
WHERE sess.type = \'USER\'
ORDER BY PROCESS
');}function
convert_field(array$n){if($n["type"]=="sdo_geometry")return"SDO_UTIL.TO_WKTGEOMETRY(".idf_escape($n["field"]).")";}function
unconvert_field(array$n,$I){return($n["type"]=="sdo_geometry"?"SDO_UTIL.FROM_WKTGEOMETRY($I)":$I);}function
support($Zd){return
preg_match('~^(columns|database|drop_col|fast_status|indexes|descidx|processlist|sql|status|table|trigger|variables|view|view_trigger)$~',$Zd);}}class
Adminer{static$instance;var$error='';function
name(){return"<a href='https://www.adminer.org/'".target_blank()." id='h1'><img src='".h(preg_replace("~\\?.*~","",ME)."?file=logo.svg&version=6.3.3+156be92a")."' width='24' height='24' alt='' id='logo'>Adminer</a>";}function
credentials(){return[SERVER,$_GET["username"],get_password()];}function
connectSsl(){}function
permanentLogin($i=false){return
password_file($i);}function
bruteForceKey(){return$_SERVER["REMOTE_ADDR"];}function
verifyLoginToken(){return
true;}function
serverName($N){return
h($N);}function
database(){return
DB;}function
databases($se=true){return
get_databases($se);}function
pluginsLinks(){}function
operators($Km=null){return
driver()->operators($Km);}function
schemas(){$I=schemas();if($_GET["ns"]!=""&&!in_array($_GET["ns"],$I))array_unshift($I,$_GET["ns"]);return$I;}function
queryTimeout(){return
2;}function
afterConnect(){}function
headers(){}function
csp(array$nc){return$nc;}function
verifyVersion(){return
true;}function
donation(){return"<a href='https://www.adminer.org/donation/'".target_blank()." id='donation' title='".'Donate'."'>❤️</a>";}function
serviceWorker(){service_worker();}function
manifest(){$rf=$_SERVER["HTTP_HOST"]?:$_SERVER["SERVER_NAME"];$Al=preg_replace('~\?.*~','',ME)?:'.';return['name'=>"Adminer".($rf!=""?" - $rf":""),'short_name'=>'Adminer','description'=>'Database management in a single PHP file','start_url'=>$Al,'scope'=>$Al,'display'=>'minimal-ui','icons'=>[['src'=>preg_replace("~\\?.*~","",ME)."?file=logo.svg&version=6.3.3+156be92a",'sizes'=>'any','type'=>'image/svg+xml']],];}function
head($sc=null){return
true;}function
bodyClass(){echo" adminer";}function
css(){$I=[];foreach(["","-dark"]as$Fh){$p="adminer$Fh.css";if(file_exists($p)){$ge=file_get_contents($p);$I["$p?v=".crc32($ge)]=($Fh?"dark":(preg_match('~prefers-color-scheme:\s*dark~',$ge)?'':'light'));}}return$I;}function
loginForm(){echo"<table class='layout'>\n",adminer()->loginFormField('driver','<tr><th id="label-driver">'.'System'.'<td>',html_select("auth[driver]",SqlDriver::$drivers,DRIVER,on('change','loginDriver'),'label-driver')),adminer()->loginFormField('server','<tr><th id="label-server">'.'Server'.'<td>',"<input name='auth[server]' aria-labelledby='label-server' value='".h(SERVER)."' title='".'hostname[:port] or :socket'."' placeholder='localhost' autocapitalize='off'>"),adminer()->loginFormField('username','<tr><th id="label-username">'.'Username'.'<td>','<input name="auth[username]" id="username" aria-labelledby="label-username" autofocus value="'.h($_GET["username"]).'" autocomplete="username" autocapitalize="off">'.script("fire(qs('#username').form['auth[driver]'], 'change');")),adminer()->loginFormField('password','<tr><th id="label-password">'.'Password'.'<td>','<input type="password" name="auth[password]" aria-labelledby="label-password" autocomplete="current-password">'),adminer()->loginFormField('db','<tr><th id="label-db">'.'Database'.'<td>','<input name="auth[db]" aria-labelledby="label-db" value="'.h($_GET["db"]).'" autocapitalize="off">'),"</table>\n","<p><input type='submit' value='".'Login'."'>\n",checkbox("auth[permanent]",1,$_COOKIE["adminer_permanent"],'Permanent login')."\n";}function
loginFormField($B,$if,$Y){return$if.$Y."\n";}function
login($Wg,#[\SensitiveParameter]
$E){if($E=="")return'Adminer does not support accessing a database without a password.'.require_password_link(null);if(!Driver::$passwords)return'The database does not support passwords.'.require_password_link($E);if(!password_required())return'The server accepts any password, so filling it in protects nothing.'.require_password_link($E);return
true;}function
tableName(array$Km){return
h($Km["Name"]);}function
fieldName(array$n,$C=0){$U=$n["full_type"].($n["null"]?" NULL":"");$f=$n["comment"];return'<span title="'.h($U.($f!=""?($U?": ":"").$f:'')).'">'.h($n["field"]).'</span>';}function
commentValue($U,$f){if($f==""||$U=='SCHEMA'||$U=='TABLE'||$U=='COLUMN')return
h($f);$Yj=function($jl,$lb='td'){return
preg_replace('~^~m','<tr>',preg_replace('~\|~',"<$lb>",preg_replace('~\|$~m',"",rtrim($jl))));};$R='(\+--[-+]+\+\n)';$J='(\| .* \|\n)';return"<pre>\n".preg_replace_callback("~^$R?$J$R?($J*)$R?~m",function($A)use($Yj){return"<table>\n".($A[1]?"<thead>".$Yj($A[2],'th')."<tbody>\n":$Yj($A[2])).$Yj($A[4])."\n</table>";},preg_replace('~(\n(    -|mysql)&gt; )(.+)~',"\\1<code class='jush-sql'>\\3</code>",preg_replace('~(.+)\n---+\n~',"<b>\\1</b>\n",h($f))))."</pre>\n";}function
commentInput($U,$c,$f){$Y=h($f);return(preg_match('~\n~',$Y)?"<textarea$c rows='2' cols='".($U=='TABLE'?20:30)."' style='vertical-align: bottom;'>\n$Y</textarea>":"<input$c value='$Y'>");}function
selectLinks(array$Km,$O=""){$B=$Km["Name"];echo'<p class="links">';$Rg=[];if($B!="")$Rg["select"]='Select data';if(support("table")||support("indexes"))$Rg["table"]='Show structure';if(support("table")){if(is_view($Km)){if(support("view"))$Rg["view"]='Alter view';}elseif(function_exists('Adminer\alter_table')&&$B!="")$Rg["create"]='Alter table';}if($O!==null)$Rg["edit"]='New item';foreach($Rg
as$x=>$X)echo" <a href='".h(ME)."$x=".url_escape($B).($x=="edit"?$O:"")."'".bold(isset($_GET[$x])).">$X</a>";echo"\n";}function
foreignKeys($R){return
foreign_keys($R);}function
backwardKeys($R,$Jm){return[];}function
backwardKeysPrint(array$Ra,array$J){}function
selectQuery($G,$tm,$Xd=false){$I="\n";if(!$Xd&&($Fo=driver()->warnings())){$t="warnings";$I=", <a href='#$t' class='toggle'>".'Warnings'."</a>"."$I<div id='$t' class='hidden'>\n$Fo</div>\n";}return"<p><code class='sql jush-".JUSH."'>".h(str_replace("\n"," ",$G))."</code> <span class='time'>(".format_time($tm).")</span>".(support("sql")?" <a href='".h(ME)."sql=".url_escape($G)."' class='hover'>".'Edit'."</a>":"").$I;}function
sqlCommandQuery($G){return
shorten_utf8(trim($G),1000);}function
sqlPrintAfter(){}function
sqlUrlLength(){return
2000;}function
explain(Db$g,$G,array$Yi){$H=explain($g,$G);if(!$H)return"";ob_start();print_select_result($H,$g,$Yi);return
ob_get_clean();}function
rowDescription($R){return"";}function
rowDescriptions(array$K,array$ve){return$K;}function
selectLink($X,array$n){}function
selectVal($X,$_,array$n,$fj){$I=($X===null?"<i>NULL</i>":(preg_match("~char|binary|boolean~",$n["type"])&&!preg_match("~var~",$n["type"])?"<code>$X</code>":(preg_match('~^jsonb?$~',$n["full_type"])?"<code class='jush-json'>$X</code>":$X)));if(is_blob($n)&&!is_utf8($X))$I="<i>".lang_format(['%d byte','%d bytes'],strlen($fj))."</i>";return($_?"<a href='".h($_)."'".(is_url($_)?target_blank():"").">$I</a>":$I);}function
editVal($X,array$n){return$X;}function
config(){return[];}function
tableStructurePrint(array$o,$Km=null){echo"<div class='scrollable'>\n","<table class='nowrap odds'>\n","<thead><tr><th>".'Column'."<th>".'Type'.(support("comment")?"<th>".'Comment':"")."<tbody>\n";$qo=(support("type")?types():[]);foreach($o
as$n){echo"<tr><th>".h($n["field"]).doc_link([JUSH=>$n["doc"]]);$U=h($n["full_type"]);$Hb=h($n["collation"]);echo"<td><span title='$Hb'>".(in_array($U,$qo)?"<a href='".h(ME.'type='.url_escape($U))."'>$U</a>":$U.($Hb&&isset($Km["Collation"])&&$Hb!=$Km["Collation"]?" $Hb":""))."</span>",($n["null"]?" <i>NULL</i>":""),($n["auto_increment"]?" <i>".'Auto Increment'."</i>":""),(isset($n["default"])?" <span title='".'Default value'."'>[<b>".($n["generated"]||$n["default_sql"]?"<code class='sql jush-".JUSH."'>".shorten_utf8(preg_replace('~\s+~',' ',ltrim($n["default"])),80,"</code>"):h($n["default"]))."</b>]</span>":""),(support("comment")?"<td>".adminer()->commentValue('COLUMN',$n["comment"]):""),"\n";}echo"</table>\n","</div>\n";}function
tableIndexesPrint(array$w,array$Km){$vj=false;foreach($w
as$B=>$v)$vj|=!!$v["partial"];echo"<table>\n";$Bc=first(driver()->indexAlgorithms($Km));foreach($w
as$B=>$v){ksort($v["columns"]);$hk=[];foreach($v["columns"]as$x=>$X)$hk[]="<i>".h($X)."</i>".($v["lengths"][$x]?"(".h($v["lengths"][$x]).")":"").($v["descs"][$x]?" DESC":"");echo"<tr title='".h($B)."'>","<th>".h($v["type"]).($Bc&&$v['algorithm']!=$Bc?" (".h($v['algorithm']).")":""),"<td>".implode(", ",$hk).($v["invalid"]?" <span class='error'>INVALID</span>":"");if($vj)echo"<td>".($v['partial']?"<code class='sql jush-".JUSH."'>WHERE ".h($v['partial']):"");echo"\n";}echo"</table>\n";}function
namePattern($U){if($U=="FOREIGN"||$U=="CHECK")return"";if($U=="TRIGGER")return"{table}_{timing}{event}";return(JUSH=="sql"?"":"{table}_")."{columns}";}function
selectColumnInput($c,array$e,$Y="",$Nj=""){return
select_input($c,$e,$Y,$Nj);}function
selectColumnsPrint(array$M,array$e){print_fieldset("select",'Select',$M);$s=0;$M[""]=[];foreach($M
as$x=>$X){$X=idx($_GET["columns"],$x,[]);$d=adminer()->selectColumnInput(" name='columns[$s][col]' aria-labelledby='legend-select' data-default=''".on('change',($x!==""?'selectFieldChange':'selectAddRow')),$e,$X["col"]);echo"<div>".(driver()->functions||driver()->grouping?html_select("columns[$s][fun]",[-1=>""]+array_filter(['Functions'=>driver()->functions,'Aggregation'=>driver()->grouping]),$X["fun"]," data-default=''".on('change',($x!==""?'helpClose':'selectFunAddRow')).on_help_value(' (.*)|$','($1)'),'legend-select')."($d)":$d)."</div>\n";$s++;}echo"</div></fieldset>\n";}function
selectSearchPrint(array$Z,array$e,array$w,$Km=null){print_fieldset("search",'Search',$Z);foreach($w
as$s=>$v){if($v["type"]=="FULLTEXT")echo"<div>(<i>".implode("</i>, <i>",array_map('Adminer\h',$v["columns"]))."</i>) ".h(driver()->fulltextOperator)," <input type='search' name='fulltext[".h($s)."]' aria-labelledby='legend-search'"." value='".h(idx($_GET["fulltext"],$s))."' data-default=''".on('input','selectFieldChange').">",(JUSH=='sql'?checkbox("boolean[$s]",1,isset($_GET["boolean"][$s]),"BOOL"):''),"</div>\n";}$Ni=adminer()->operators($Km);foreach(array_merge((array)$_GET["where"],[[]])as$s=>$X){$s=number($s);if(!$X||(("$X[col]$X[val]"!=""||preg_match('~NULL$~',$X["op"]))&&in_array($X["op"],$Ni)))echo"<div>".adminer()->selectColumnInput(" name='where[$s][col]' aria-labelledby='legend-search' data-default=''".on('change',($X?'selectFieldChange':'selectAddRow')),$e,$X["col"],"(".'anywhere'.")"),html_select("where[$s][op]",$Ni,$X["op"]," data-default='".h(first($Ni))."'".on('change','selectFirstChange'),'legend-search'),"<input type='search' name='where[$s][val]' aria-labelledby='legend-search' value='".h($X["val"])."' data-default=''".on('input','selectFirstChange').on('keydown','selectSearchKeydown').on('search','selectSearchSearch').">","</div>\n";}echo"</div></fieldset>\n";}function
selectOrderPrint(array$C,array$e,array$w){print_fieldset("sort",'Sort',$C);$s=0;foreach((array)$_GET["order"]as$x=>$X){if($X!=""){echo"<div>".adminer()->selectColumnInput(" name='order[$s]' aria-labelledby='legend-sort' data-default=''".on('change','selectFieldChange'),$e,$X),checkbox("desc[$s]",1,isset($_GET["desc"][$x]),'descending')."</div>\n";$s++;}}echo"<div>".adminer()->selectColumnInput(" name='order[$s]' aria-labelledby='legend-sort' data-default=''".on('change','selectAddRow'),$e),checkbox("desc[$s]",1,false,'descending')."</div>\n","</div></fieldset>\n";}function
selectLimitPrint($z){echo"<fieldset><legend id='legend-limit'>".'Limit'."</legend><div>","<input type='number' name='limit' class='size' aria-labelledby='legend-limit' value='".h($z?:"")."' data-default='50'".on('input','selectFieldChange').">","</div></fieldset>\n";}function
selectLengthPrint($kn){echo"<fieldset><legend id='legend-length'>".'Text length'."</legend><div>","<input type='number' name='text_length' class='size' aria-labelledby='legend-length' value='".h($kn)."' data-default='100'>","</div></fieldset>\n";}function
selectActionPrint(array$w){echo"<fieldset><legend>".'Action'."</legend><div>","<input type='submit' value='".'Select'."'>"," <span id='noindex' title='".'Full table scan'."'></span>","<script".nonce().">\n","const indexColumns = ";$e=[];foreach($w
as$v){$rc=reset($v["columns"]);if($v["type"]!="FULLTEXT"&&$rc)$e[$rc]=1;}$e[""]=1;foreach($e
as$x=>$X)json_row($x);echo";\n","selectFieldChange.call(qs('#form')['select']);\n","</script>\n","</div></fieldset>\n";}function
selectCommandPrint(){return!information_schema(DB);}function
selectImportPrint(){return!information_schema(DB);}function
selectEmailPrint(array$sd,array$e){}function
selectColumnsProcess(array$e,array$w){$M=[];$Oe=[];foreach((array)$_GET["columns"]as$x=>$X){if($X["fun"]=="count"||($X["col"]!=""&&(!$X["fun"]||in_array($X["fun"],driver()->functions)||in_array($X["fun"],driver()->grouping)))){$M[$x]=apply_sql_function($X["fun"],($X["col"]!=""?idf_escape($X["col"]):"*"));if(!in_array($X["fun"],driver()->grouping))$Oe[]=$M[$x];}}return[$M,$Oe];}function
selectSearchProcess(array$o,array$w,$Km=null){$I=[];foreach($w
as$s=>$v){if($v["type"]=="FULLTEXT"&&idx($_GET["fulltext"],$s)!="")$I[]=driver()->fulltextSql($s,$v,$_GET["fulltext"][$s],isset($_GET["boolean"][$s]));}$Ni=adminer()->operators($Km);foreach((array)$_GET["where"]as$x=>$X){$X+=["col"=>"","op"=>first($Ni),"val"=>""];$_GET["where"][$x]=$X;$Fb=$X["col"];if(("$Fb$X[val]"!=""||preg_match('~NULL$~',$X["op"]))&&in_array($X["op"],$Ni)){if($X["op"]=="SQL"&&(!$_POST||!verify_token()))SqlDb::$untrusted=true;$Sb=[];foreach(($Fb!=""?[$Fb=>idx($o,$Fb,[])]:$o)as$B=>$n){if($Fb!=""||is_searchable($n,$X))$Sb[]=adminer()->selectSearchCondition(driver()->convertSearch(idf_escape($B),$X,$n),$X["op"],$X["val"]);}$I[]=(count($Sb)==1?$Sb[0]:($Sb?"(".implode(" OR ",$Sb).")":"1 = 0"));}}return$I;}function
selectSearchCondition($d,$Ji,$X){if(preg_match('~IN$~',$Ji))return"$d $Ji ".($X!=""?process_in($X):"(NULL)");if($Ji=="BETWEEN")return"$d $Ji ".process_between($X);if($Ji=="SQL")return"$d $X";if(preg_match('~^(I?LIKE) %%$~',$Ji,$A))return"$d $A[1] ".q("%$X%");if($Ji=="FIND_IN_SET")return"$Ji(".q($X).", $d)";return"$d $Ji".(!preg_match('~NULL$~',$Ji)?" ".q($X):"");}function
selectOrderProcess(array$o,array$w){$I=[];foreach((array)$_GET["order"]as$x=>$X){if($X!=""){$r=preg_match('~^((COUNT\(DISTINCT |([A-Z0-9_]+)\()(`(?:[^`\\\\]|``)+`|"(?:[^"\\\\]|"")+")\)|COUNT\(\*\))$~',$X,$A)&&($A[3]==""||in_array(strtolower($A[3]),array_merge(driver()->functions,driver()->grouping)));$I[]=($r?$X:idf_escape($X)).(isset($_GET["desc"][$x])?" DESC".(JUSH=='pgsql'&&(!isset($o[$X])||$o[$X]["null"])?" NULLS LAST":""):"");}}return$I;}function
selectLimitProcess(){return(isset($_GET["limit"])?intval($_GET["limit"]):50);}function
selectLengthProcess(){return(isset($_GET["text_length"])?"$_GET[text_length]":"100");}function
selectEmailProcess(array$Z,array$ve){return
false;}function
selectQueryBuild(array$M,array$Z,array$Oe,array$C,$z,$D){return"";}function
executeQuery($G,$jb){return$jb();}function
messageQuery($G,$mn,$Xd=false){restart_session();$of=&get_session("queries");if(!idx($of,$_GET["db"]))$of[$_GET["db"]]=[];if(strlen($G)>1e6)$G=preg_replace('~[\x80-\xFF]+$~','',substr($G,0,1e6))."\n…";$of[$_GET["db"]][]=[$G,time(),$mn];$lm="sql-".count($of[$_GET["db"]]);$I="<a href='#$lm' class='toggle'>".'SQL command'."</a> ".copy_icon()."\n";if(!$Xd&&($Fo=driver()->warnings())){$t="warnings-".count($of[$_GET["db"]]);$I="<a href='#$t' class='toggle'>".'Warnings'."</a>, $I<div id='$t' class='hidden'>\n$Fo</div>\n";}return" <span class='time'>".@date("H:i:s")."</span>"." $I<div id='$lm' class='hidden'><pre><code class='jush-".JUSH."'".(utf8_length($G)>1e4?" data-full='".h($G)."'":"").">".shorten_utf8($G,1e4)."</code></pre>".($mn?" <span class='time'>($mn)</span>":'').(support("sql")?'<p><a href="'.h(str_replace("db=".url_escape(DB),"db=".url_escape($_GET["db"]),ME).'sql=&history='.(count($of[$_GET["db"]])-1)).'">'.'Edit'.'</a>':'').'</div>';}function
error(){return
error();}function
editRowPrint($R,array$o,$J,$co,$G='',$mn=''){echo($G!=""?"<p><code class='sql jush-".JUSH."'>".h(str_replace("\n"," ",$G))."</code> <span class='time'>($mn)</span>\n":"");}function
editFunctions(array$n){$I=($n["null"]?"NULL/":"");$ef=isset($_GET["select"])||where($_GET);foreach([driver()->insertFunctions,driver()->editFunctions]as$x=>$Ie){if(!$x||(!isset($_GET["call"])&&$ef)){foreach($Ie
as$Jj=>$X){if(!$Jj||preg_match("~$Jj~",$n["type"]))$I
.="/$X";}}if($x&&$Ie&&!preg_match('~set|bool~',$n["type"])&&!is_blob($n))$I
.="/SQL";}if($n["auto_increment"]&&!$ef)$I='Auto Increment';return
explode("/",$I);}function
editInput($R,array$n,$c,$Y){if($n["type"]=="enum")return(isset($_GET["select"])?"<label><input type='radio'$c value='orig' checked><i>".'original'."</i></label> ":"").enum_input("radio",$c,$n,$Y,"NULL");return"";}function
editHint($R,array$n,$Y){return"";}function
processInput(array$n,$Y,$r=""){if($r=="SQL")return$Y;$B=$n["field"];$I=q($Y);if(preg_match('~^(now|getdate|uuid)$~',$r))$I="$r()";elseif(preg_match('~^current_(date|timestamp)$~',$r))$I=$r;elseif(preg_match('~^([+-]|\|\|)$~',$r))$I=idf_escape($B)." $r $I";elseif(preg_match('~^[+-] interval$~',$r))$I=idf_escape($B)." $r ".(preg_match("~^(\\d+|'[0-9.: -]') [A-Z_]+\$~i",$Y)&&JUSH!="pgsql"?$Y:$I);elseif(preg_match('~^(addtime|subtime|concat)$~',$r))$I="$r(".idf_escape($B).", $I)";elseif(preg_match('~^(md5|sha1|password|encrypt)$~',$r))$I="$r($I)";return
unconvert_field($n,$I);}function
dumpOutput(){$I=['text'=>'open','file'=>'save'];if(function_exists('gzencode'))$I['gz']='gzip';return$I;}function
dumpFormat(){return(support("dump")?['sql'=>'SQL']:[])+['csv'=>'CSV,','csv;'=>'CSV;','tsv'=>'TSV'];}function
dumpPrint(){}function
dumpDatabase($k){}function
dumpTable($R,$Am,$jg=0){if($_POST["format"]!="sql"){echo"\xef\xbb\xbf";if($Am)dump_csv(array_keys(fields($R)));}else{if($jg==2){$o=[];foreach(fields($R)as$B=>$n)$o[]=idf_escape($B)." ".full_type_sql($n);$i="CREATE TABLE ".table($R)." (".implode(", ",$o).")";}else$i=create_sql($R,$_POST["auto_increment"],$Am);set_utf8mb4($i);if($Am&&$i){if(($Am=="DROP+CREATE"&&!function_exists('Adminer\drop_sql'))||$jg==1)echo"DROP ".($jg==2?"VIEW":"TABLE")." IF EXISTS ".table($R).";\n";if($jg==1)$i=remove_definer($i);echo"$i;\n\n";}}}function
dumpData($R,$Am,$G,array$M=[],array$Z=[],array$Oe=[],array$C=[]){if($Am){$hh=(JUSH=="sqlite"?0:1048576);$o=[];$yf=false;if($_POST["format"]=="sql"){if($Am=="TRUNCATE+INSERT"&&!function_exists('Adminer\truncate_all_sql'))echo
truncate_sql($R).";\n";$o=fields($R);if(JUSH=="mssql"){foreach($o
as$n){if($n["auto_increment"]){echo"SET IDENTITY_INSERT ".table($R)." ON;\n";$yf=true;break;}}}}$H=($G!=""?connection()->query($G,1):driver()->select($R,($M?:["*"]),$Z,$Oe,$C,0));if($H){$Uf="";$cb="";$sg=[];$Je=[];$kj="";$Cm="";$be=($R!=''?'fetch_assoc':'fetch_row');$jc=0;while($J=$H->$be()){if(!$sg){$xo=[];foreach($J
as$X){$n=$H->fetch_field();if(idx($o[$n->name],'generated')||(JUSH=="mssql"&&isset($o[$n->name])&&!isset($o[$n->name]["privileges"]["insert"]))){$Je[$n->name]=true;continue;}$sg[]=$n->name;if(JUSH=="pgsql"&&isset($o[$n->name])&&is_identity_always($o[$n->name]))$kj=" OVERRIDING SYSTEM VALUE";$x=idf_escape($n->name);$xo[]="$x = VALUES($x)";}$Cm=($Am=="INSERT+UPDATE"?"\nON DUPLICATE KEY UPDATE ".implode(", ",$xo):"").";\n";}foreach($J
as$x=>$X){if(is_array($X))$J[$x]=json_encode($X,JSON_UNESCAPED_UNICODE|JSON_UNESCAPED_SLASHES);}if($_POST["format"]!="sql"){if($Am=="table"){dump_csv($sg);$Am="INSERT";}dump_csv($J);}else{if(!$Uf)$Uf="INSERT INTO ".table($R)." (".implode(", ",array_map('Adminer\idf_escape',$sg)).")$kj VALUES";foreach($J
as$x=>$X){if($Je[$x]){unset($J[$x]);continue;}$n=$o[$x];$J[$x]=($X===null?"NULL":($X===false?0:unconvert_field($n,preg_match(number_type(),$n["type"])&&!preg_match('~\[~',$n["full_type"])&&is_numeric($X)?$X:(!is_blob($n)||is_utf8($X)?q($X):driver()->quoteBinary($X)))));}$jl=($hh?"\n":" ")."(".implode(",\t",$J).")";if(!$cb)$cb=$Uf.$jl;elseif(JUSH=='mssql'?$jc%1000!=0:strlen($cb)+4+strlen($jl)+strlen($Cm)<$hh)$cb
.=",$jl";else{echo$cb.$Cm;$cb=$Uf.$jl;}}$jc++;}if($cb)echo$cb.$Cm;}elseif($_POST["format"]=="sql")echo"-- ".str_replace("\n"," ",connection()->error)."\n";else
dump_csv([connection()->error]);if($yf)echo"SET IDENTITY_INSERT ".table($R)." OFF;\n";}}function
dumpFilename($wf){return
friendly_url($wf!=""?$wf:(SERVER?:"localhost"));}function
dumpHeaders($wf,$Mh=false){$jj=$_POST["output"];$Sd=(preg_match('~sql~',$_POST["format"])?"sql":($Mh?"tar":"csv"));header("Content-Type: ".($jj=="gz"?"application/x-gzip":($Sd=="tar"?"application/x-tar":($Sd=="sql"||$jj!="file"?"text/plain":"text/csv")."; charset=utf-8")));if($jj=="gz"){ob_start(function($Q){return
gzencode($Q);},1e6);}return$Sd;}function
dumpFooter(){if($_POST["format"]=="sql")echo"-- ".gmdate("Y-m-d H:i:s e")."\n";}function
importServerPath(){return"adminer.sql";}function
importPrint(){}function
importProcess(){return
false;}function
homepage(){echo'<p class="links">'.($_GET["ns"]==""&&support("database")?'<a href="'.h(ME).'database=">'.'Alter database'."</a>\n":""),(support("scheme")?"<a href='".h(ME)."scheme='>".($_GET["ns"]!=""?'Alter schema':'Create schema')."</a>\n":""),($_GET["ns"]!==""?'<a href="'.h(ME).'schema=">'.'Database schema'."</a>\n":""),(support("privileges")?"<a href='".h(ME)."privileges='>".'Privileges'."</a>\n":"");if($_GET["ns"]!=="")echo(support("routine")?"<a href='#routines'>".'Routines'."</a>\n":""),(support("sequence")?"<a href='#sequences'>".'Sequences'."</a>\n":""),(support("type")?"<a href='#user-types'>".'User types'."</a>\n":""),(support("event")?"<a href='#events'>".'Events'."</a>\n":"");return
true;}function
navigation($Eh){echo"<h1>".adminer()->name()." <span class='version'>".VERSION;$gi=$_COOKIE["adminer_version"];$_o=(version_compare(VERSION,$gi)<0?h($gi):"").version_iframe();echo" <a href='https://www.adminer.org/#download'".target_blank()." id='version'".($_o?"":" hidden").">$_o</a>","</span></h1>\n";if($Eh=="auth"){$jj="";foreach((array)$_SESSION["pwds"]as$zo=>$Ql){foreach($Ql
as$N=>$ro){$B=h(get_setting("vendor-$zo-$N")?:get_driver($zo));foreach($ro
as$V=>$E){if($B&&$E!==null){$_c=$_SESSION["db"][$zo][$N][$V];foreach(($_c?array_keys($_c):[""])as$k)$jj
.="<li><a href='".h(auth_url($zo,$N,$V,$k))."'>($B) ".h("$V@").($N!=""?adminer()->serverName($N):"").h($k!=""?" - $k":"")."</a>\n";}}}}if($jj)echo"<ul id='logins'".on('mouseover','menuOver').on('mouseout','menuOut').">\n$jj</ul>\n";}else{$T=[];if($_POST&&!$Eh&&DB!=""){connection()->select_db(DB);if(support("scheme")&&$_GET["ns"]!="")set_schema($_GET["ns"]);}if($_GET["ns"]!==""&&!$Eh&&DB!="")$T=table_status('',true);adminer()->syntaxHighlighting($T);adminer()->databasesPrint($Eh);$ja=[];if(DB==""||!$Eh){if(support("sql")){$ja['sql']="<a href='".h(ME)."sql='".bold(isset($_GET["sql"])&&!isset($_GET["import"])).">".'SQL command'."</a>";$ja['import']="<a href='".h(ME)."import='".bold(isset($_GET["import"])).">".'Import'."</a>";}$ja['dump']="<a href='".h(ME)."dump=".url_escape(isset($_GET["table"])?$_GET["table"]:$_GET["select"])."' id='dump'".bold(isset($_GET["dump"])).">".'Export'."</a>";}$Df=$_GET["ns"]!==""&&!$Eh&&DB!="";if($Df&&function_exists('Adminer\alter_table'))$ja['create']='<a href="'.h(ME).'create="'.bold($_GET["create"]==="").">".'Create table'."</a>";$ja=adminer()->menuActions($ja,$Eh);echo($ja?"<p class='links'>\n".implode("\n",$ja)."\n":"");$ul=[];if($Df){if(function_exists('Adminer\alter_table'))$ul[]=['Create table',ME."create="];if(support("view"))$ul[]=['Create view',ME."view="];$ul[]=['Database schema',ME."schema="];$ae=['routine'=>['routines','Routines'],'sequence'=>['sequences','Sequences'],'type'=>['user-types','User types'],'event'=>['events','Events'],];foreach($ae
as$Zd=>$tl){if(support($Zd))$ul[]=[$tl[1],substr(ME,0,-1)."#$tl[0]"];}}if(DB!=""&&!$Eh&&support("extension"))$ul[]=['Extensions',preg_replace('~&ns=[^&]*~','',ME)."ns=#extensions"];$Pl=['privileges'=>'Privileges','processlist'=>'Process list','variables'=>'Variables','status'=>'Status',];foreach($Pl
as$x=>$X){if(support($x))$ul[]=[$X,preg_replace('~&(db|ns)=[^&]*~','',ME)."$x="];}echo($ul?script("jumpSections.unshift(...".json_encode($ul,JSON_UNESCAPED_UNICODE).");"):"");if($Df){if($T)adminer()->tablesPrint($T);else
echo"<p class='message'>".'No tables.'."</p>\n";}}}function
syntaxHighlighting(array$T){echo
script_src(preg_replace("~\\?.*~","",ME)."?file=jush.js&version=6.3.3+156be92a",true);$Hh=preg_replace('~<(?=/script)~i','<\\',Driver::jushModule());echo($Hh?script("addEventListener('DOMContentLoaded', () => {\n$Hh\n});"):"");if(support("sql")){echo"<script".nonce().">\n";if($T){$Rg=[];foreach($T
as$R=>$U)$Rg[]=js_escape_re($R);echo"var jushLinks = { ".JUSH.":";json_row(js_escape(ME).(support("table")?"table":"select").'=$&','/\b(?<!\$)('.implode('|',$Rg).')(?!\$)\b/g',false);$nm=["sql","check","event","procedure","trigger","view","type","table","processlist"];if(support("routine")&&array_intersect_key($_GET,array_flip($nm))){foreach(routines()as$J)json_row(js_escape(ME).'function='.url_escape($J["SPECIFIC_NAME"]).'&name=$&','/\b'.js_escape_re($J["ROUTINE_NAME"]).'(?=["`\]]?\()/g',false);}json_row('');echo"};\n";foreach(["bac","bra","sqlite_quo","mssql_bra"]as$X)echo"jushLinks.$X = jushLinks.".JUSH.";\n";if(array_intersect_key($_GET,array_flip(["sql","check","event","procedure","trigger","view"]))){$wm=(isset($_GET["trigger"])?['INSERT INTO','UPDATE','DELETE FROM']:(isset($_GET["check"])?[]:(isset($_GET["view"])?['SELECT']:null)));$Na=Driver::jushAutocomplete($T,$wm);echo($Na?"addEventListener('DOMContentLoaded', () => { autocompleter = $Na; });\n":"");}}echo"</script>\n";}echo
script("syntaxHighlighting('".doc_version()."', '".connection()->flavor."');");}function
databasesPrint($Eh){if(support("single_db"))return;$j=adminer()->databases();if(DB&&$j&&!in_array(DB,$j))array_unshift($j,DB);echo"<form>\n<p id='dbs'>\n";hidden_fields_get();$xc=on('mousedown','dbMouseDown').on('change','dbChange');echo"<label title='".'Database'."'>".'DB'.": ".($j?html_select("db",[""=>""]+group_system($j),DB,$xc):"<input name='db' value='".h(DB)."' autocapitalize='off' size='19'>\n")."</label>","<input type='submit' value='".'Use'."'".($j?" class='hidden'":"").">\n";if(support("scheme")){if($Eh!="db"&&DB!="")echo"<br><label>".'Schema'.": ".html_select("ns",[""=>""]+group_system(adminer()->schemas(),true),$_GET["ns"],$xc)."</label>";}foreach(["import","sql","schema","dump","privileges"]as$X){if(isset($_GET[$X])){echo
input_hidden($X);break;}}echo"</p></form>\n";}function
menuActions(array$ja,$Eh){return$ja;}function
tablesPrint(array$T){echo"<ul id='tables'".on('mouseover','menuOver').on('mouseout','menuOut').">";foreach($T
as$R=>$P){$R="$R";$B=adminer()->tableName($P);if($B!=""&&!$P["dependent"])echo'<li><a href="'.h(ME).'select='.url_escape($R).'"'.bold($_GET["select"]==$R||$_GET["edit"]==$R,"select hover")." title='".'Select data'."'>".'select'."</a> ",(support("table")||support("indexes")?'<a href="'.h(ME).'table='.url_escape($R).'"'.bold(in_array($R,[$_GET["table"],$_GET["create"],$_GET["indexes"],$_GET["foreign"],$_GET["trigger"],$_GET["check"],$_GET["view"]]),(is_view($P)?"view":"structure"))." title='".'Show structure'."'>$B</a>":"<span>$B</span>")."\n";}echo"</ul>\n";}function
showVariables(){return
show_variables();}function
showStatus(){return
show_status();}function
processList(){return
process_list();}function
killProcess($t){return
kill_process($t);}function
formatSizeValue($X){return
format_number($X);}}class
Plugins{private
static$append=['backwardKeys'=>true,'config'=>true,'dumpFormat'=>true,'dumpOutput'=>true,'editFunctions'=>true,'editRowPrint'=>true,];var$plugins;var$disabled=[];var$drivers=[];var$driverFiles=[];var$error='';private$hooks=[];function
__construct($Rj){$dd=SqlDriver::$drivers;$kf=" href='https://www.adminer.org/plugins/#use'".target_blank();if($Rj===null){$Rj=[];$Va="adminer-plugins";if(is_dir($Va)){foreach(glob("$Va/*.php")as$p){$he=SqlDriver::$drivers;$this->includeOnce($p);foreach(array_diff_key(SqlDriver::$drivers,$he)as$t=>$B)$this->driverFiles[$t]=$p;}}if(file_exists("$Va.php")){$Ff=$this->includeOnce("$Va.php");if(is_array($Ff)){foreach($Ff
as$x=>$Oj)$Rj[is_object($Oj)?get_class($Oj):$x]=$Oj;}else$this->error
.=sprintf('%s must <a%s>return an array</a>.',"<b>$Va.php</b>",$kf)."<br>";}foreach(get_declared_classes()as$Ab){if(!$Rj[$Ab]&&(preg_match('~^Adminer\w~i',$Ab)||is_subclass_of($Ab,'Adminer\Plugin'))){$Gk=new
\ReflectionClass($Ab);$ac=$Gk->getConstructor();if($ac&&$ac->getNumberOfRequiredParameters())$this->error
.=sprintf('<a%s>Configure</a> %s in %s.',$kf,"<b>$Ab</b>","<b>$Va.php</b>")."<br>";else$Rj[$Ab]=new$Ab;}}}$Zf=array_filter($Rj,function($Oj){return!is_object($Oj);});if($Zf){$this->error
.=sprintf('Every plugin must <a%s>be an object</a>.',$kf)."<br>";$Rj=array_diff_key($Rj,$Zf);}$Gm=get_setting("plugins","adminer_config");foreach($Rj
as$x=>$Oj){if($Oj
instanceof
Plugin&&$Oj::$optional){$um=idx($Gm,get_class($Oj));if($um!==null?!$um:!$Oj->enabled){$this->disabled[]=$Oj;unset($Rj[$x]);}}}$this->drivers=array_diff_key(SqlDriver::$drivers,$dd);$this->plugins=$Rj;$oa=new
Adminer;$Rj[]=$oa;$Gk=new
\ReflectionObject($oa);foreach($Gk->getMethods()as$Bh){foreach($Rj
as$Oj){$B=$Bh->getName();if(method_exists($Oj,$B))$this->hooks[$B][]=$Oj;}}}function
includeOnce($p){return
include_once"./$p";}static
function
pluginName($Oj){return
preg_replace('~^ Adminer\\\\? ~','',preg_replace('~[A-Z]~',' $0',get_class($Oj)));}static
function
describe($Oj){$Lc=(method_exists($Oj,'description')?$Oj->description():"");if(!$Lc){$Gk=new
\ReflectionObject($Oj);if(preg_match('~^/[\s*]+(.+?)(?:\s*\*/)?$~m',$Gk->getDocComment(),$A))$Lc=$A[1];}$ol=(method_exists($Oj,'screenshot')?$Oj->screenshot():"");return
h($Lc).($ol?($Lc?" ":"")."(<a href='".h($ol)."'".target_blank().">".'screenshot'."</a>)":"");}static
function
checksum($p){$ge=str_replace("\r","",file_get_contents($p));$ge=preg_replace('~\n\tprotected \$translations = array\(.*?\n\t\);~s','',$ge);return
dechex(crc32($ge));}function
checksums(){$ie=array_values($this->driverFiles);foreach($this->plugins
as$Oj){$Gk=new
\ReflectionObject($Oj);$ie[]=$Gk->getFileName();}$I=[];foreach($ie
as$p)$I[basename($p,'.php')]=self::checksum($p);return$I;}static
function
officialChecksums(){return['adminer.js'=>'a0599090','backward-keys'=>'1c017d59','before-unload'=>'9674d220','config'=>'bd5d79e5','dark-switcher'=>'8c201319','database-hide'=>'e304a899','designs'=>'c0a56b18','donation'=>'365aa745','dump-alter'=>'896b579e','dump-bz2'=>'c0d6de78','dump-date'=>'512aad63','dump-json'=>'f8aa6b99','dump-xml'=>'aedd2d3a','dump-zip'=>'96882e78','edit-foreign'=>'d04a0ac8','edit-textarea'=>'a178d7d9','editor-setup'=>'a7dc3a37','editor-views'=>'5c12b185','enum-option'=>'e9005cb0','file-upload'=>'c73ea1dd','foreign-system'=>'634ce119','frames'=>'b0e1d11a','highlight-codemirror'=>'ada4b569','highlight-monaco'=>'95cf93b3','highlight-prism'=>'19933b19','import-csv'=>'ecdf0092','login-ip'=>'57ce81f5','login-otp'=>'d8ae9ea2','login-passkey'=>'c14ec766','login-password-less'=>'e150daac','login-reverse-proxy'=>'24558ea2','login-servers'=>'3bf04d85','login-ssl'=>'c49b04dc','login-table'=>'f3b6e8e','menu-links'=>'55b9b15c','name-patterns'=>'84c10d09','remote-color'=>'c5e74631','row-numbers'=>'aed57871','select-email'=>'c33a2661','select-expression'=>'d743138e','select-foreign'=>'2c6bb6c3','select-image'=>'19dd2499','slugify'=>'7b422f0e','sql-gemini'=>'d65d01df','sql-log'=>'b9aa4ea6','sql-url-length'=>'cd70f1a0','table-indexes-structure'=>'e0b1433','table-structure'=>'f71ec61b','tables-filter'=>'2729bf7','timeout'=>'9e9bce60','version-github'=>'627cadf9','version-noverify'=>'966937e9','clickhouse'=>'f19bf2a2','elastic'=>'bd58c6f1','firebird'=>'43b76aae','igdb'=>'f5829009','imap'=>'bf453795','mongo'=>'5ba1893c','redis'=>'5ffa6741','simpledb'=>'b32161b0',];}function
__call($B,array$rj){$Da=[];foreach($rj
as$x=>$X)$Da[]=&$rj[$x];$I=null;foreach($this->hooks[$B]as$Oj){$Y=call_user_func_array([$Oj,$B],$Da);if($Y!==null){if(!self::$append[$B])return$Y;$I=$Y+(array)$I;}}return$I;}}abstract
class
Plugin{static$optional=false;var$enabled=true;protected$translations=[];function
disable(){$this->enabled=false;return$this;}function
description(){return$this->lang('');}function
screenshot(){return"";}protected
function
lang($u,$pi=null){$Da=func_get_args();$Da[0]=idx($this->translations[LANG],$u)?:$u;return
call_user_func_array('Adminer\lang_format',$Da);}}class
Password{private$password_hash;private$password_matches=null;function
__construct($Fj){$this->password_hash=$Fj;}function
description(){return'Require a password verified by Adminer';}function
credentials(){$E=get_password();return[SERVER,$_GET["username"],($this->passwordMatches($E)&&!password_required()?"":$E)];}function
login($Wg,#[\SensitiveParameter]
$E){if($this->passwordMatches($E))return
true;if(!Driver::$passwords||!password_required())return
false;}protected
function
passwordMatches($E){if($this->password_matches===null)$this->password_matches=(function_exists('password_verify')&&password_verify(strval($E),$this->password_hash));return$this->password_matches;}}Adminer::$instance=(function_exists('adminer_object')?adminer_object():(is_dir("adminer-plugins")||file_exists("adminer-plugins.php")?new
Plugins(null):new
Adminer));SqlDriver::$drivers=["server"=>"MySQL / MariaDB"]+SqlDriver::$drivers;if(!defined('Adminer\DRIVER')){define('Adminer\DRIVER',"server");if(extension_loaded("mysqli")&&$_GET["ext"]!="pdo"){class
Db
extends
\mysqli{static$instance;var$extension="MySQLi",$flavor='';function
__construct(){parent::init();}function
attach(array$N,$V,#[\SensitiveParameter]
$E){mysqli_report(MYSQLI_REPORT_OFF);$Sj=$N["port"];$ud=("$N[host]$Sj$N[socket]"=="");$sm=adminer()->connectSsl();$mo=($sm&&($sm['key']||$sm['cert']||$sm['ca']||isset($sm['verify'])));if($mo)$this->ssl_set($sm['key'],$sm['cert'],$sm['ca'],'','');$I=@$this->real_connect((!$ud?$N["host"]:ini_get("mysqli.default_host")),(!$ud||$V!=""?$V:ini_get("mysqli.default_user")),(!$ud||$V.$E!=""?$E:ini_get("mysqli.default_pw")),null,($Sj!=""?intval($Sj):ini_get("mysqli.default_port")),($Sj!=""?null:$N["socket"]),($mo?($sm['verify']!==false?MYSQLI_CLIENT_SSL:64):0));$this->options(MYSQLI_OPT_LOCAL_INFILE,0);return($I?'':$this->error);}function
set_charset($qb){if($this->send_charset($qb))return
true;$this->send_charset('utf8');return$this->query("SET NAMES $qb");}private
function
send_charset($qb){return
adminer()->executeQuery("SET NAMES $qb",function()use($qb){return
parent::set_charset($qb);});}function
select_db($wc){return
adminer()->executeQuery("USE ".idf_escape($wc),function()use($wc){return
parent::select_db($wc);});}function
query($G,$Uk=MYSQLI_STORE_RESULT){return
adminer()->executeQuery($G,function()use($G,$Uk){return
parent::query($G,$Uk);});}function
multi_query($G){return
adminer()->executeQuery($G,function()use($G){return
parent::multi_query($G);});}function
next_result(){return
self::more_results()&&parent::next_result();}function
quote($Q){return"'".$this->escape_string($Q)."'";}function
inTransaction(){return
false;}function
begin(){return(method_exists($this,'begin_transaction')?adminer()->executeQuery("BEGIN",function(){return$this->begin_transaction();}):!!$this->query("BEGIN"));}function
commit($qe=0,$B=null){return
adminer()->executeQuery("COMMIT",function(){return
parent::commit();});}function
rollback($qe=0,$B=null){return
adminer()->executeQuery("ROLLBACK",function(){return
parent::rollback();});}}}elseif(extension_loaded("mysql")&&!((ini_bool("sql.safe_mode")||ini_bool("mysql.allow_local_infile"))&&extension_loaded("pdo_mysql"))){class
Db
extends
SqlDb{private$link;function
attach(array$N,$V,#[\SensitiveParameter]
$E){if(ini_bool("mysql.allow_local_infile"))return
sprintf('Disable %s or enable the %s or %s extension.',"'mysql.allow_local_infile'","MySQLi","PDO_MySQL");$Sj="$N[port]$N[socket]";$B=$N["host"].($Sj!=""?":$Sj":"");$this->link=@mysql_connect(($B!=""?$B:ini_get("mysql.default_host")),($B.$V!=""?$V:ini_get("mysql.default_user")),($B.$V.$E!=""?$E:ini_get("mysql.default_password")),true,131072);if(!$this->link)return
mysql_error();$this->server_info=mysql_get_server_info($this->link);return'';}function
set_charset($qb){return$this->send_charset($qb)||$this->send_charset('utf8');}private
function
send_charset($qb){return
adminer()->executeQuery("SET NAMES $qb",function()use($qb){return
mysql_set_charset($qb,$this->link);});}function
quote($Q){return"'".mysql_real_escape_string($Q,$this->link)."'";}function
select_db($wc){return
adminer()->executeQuery("USE ".idf_escape($wc),function()use($wc){return
mysql_select_db($wc,$this->link);});}function
query($G,$Rn=false){$H=adminer()->executeQuery($G,function()use($G,$Rn){return@($Rn?mysql_unbuffered_query($G,$this->link):mysql_query($G,$this->link));});$this->error="";if(!$H){$this->errno=mysql_errno($this->link);$this->error=mysql_error($this->link);return
false;}if($H===true){$this->affected_rows=mysql_affected_rows($this->link);$this->info=mysql_info($this->link);return
true;}return
new
Result($H);}}class
Result{var$num_rows;private$result;private$offset=0;function
__construct($H){$this->result=$H;$this->num_rows=mysql_num_rows($H);}function
fetch_assoc(){return
mysql_fetch_assoc($this->result);}function
fetch_row(){return
mysql_fetch_row($this->result);}function
fetch_field(){$I=mysql_fetch_field($this->result,$this->offset++);$I->orgtable=$I->table;$I->native_type=idx(["string"=>"varchar","real"=>"double"],$I->type,$I->type);return$I;}}}elseif(extension_loaded("pdo_mysql")){class
Db
extends
PdoDb{var$extension="PDO_MySQL";function
attach(array$N,$V,#[\SensitiveParameter]
$E){$Ri=[\PDO::MYSQL_ATTR_LOCAL_INFILE=>false];if(isset($_GET["select"]))$Ri[1012]=false;$sm=adminer()->connectSsl();if($sm){if($sm['key'])$Ri[\PDO::MYSQL_ATTR_SSL_KEY]=$sm['key'];if($sm['cert'])$Ri[\PDO::MYSQL_ATTR_SSL_CERT]=$sm['cert'];if($sm['ca'])$Ri[\PDO::MYSQL_ATTR_SSL_CA]=$sm['ca'];if(isset($sm['verify']))$Ri[\PDO::MYSQL_ATTR_SSL_VERIFY_SERVER_CERT]=$sm['verify'];}$rf=$N["host"];$Sj=$N["port"];$am=$N["socket"];return$this->dsn("mysql:charset=utf8".($rf!=""?";host=$rf":'').($Sj!=""?";port=$Sj":($am!=""?";unix_socket=$am":"")),$V,$E,$Ri);}function
set_charset($qb){return$this->query("SET NAMES $qb");}function
select_db($wc){return$this->query("USE ".idf_escape($wc));}function
query($G,$Rn=false){$this->pdo->setAttribute(\PDO::MYSQL_ATTR_USE_BUFFERED_QUERY,!$Rn);return
parent::query($G,$Rn);}}}class
Driver
extends
SqlDriver{static$extensions=["MySQLi","MySQL","PDO_MySQL"];static$jush="sql";static$serverSocket=true;var$unsigned=["unsigned","zerofill","unsigned zerofill"];var$functions=["char_length","date","from_unixtime","lower","round","floor","ceil","sec_to_time","time_to_sec","upper"];var$grouping=["avg","count","count distinct","group_concat","max","min","sum"];var$partitionBy=["HASH","LINEAR HASH","KEY","LINEAR KEY","RANGE","LIST"];function
operators($Km){return["=","<",">","<=",">=","!=","&","LIKE","LIKE %%","REGEXP","IN","BETWEEN","FIND_IN_SET","IS NULL","NOT LIKE","NOT REGEXP","NOT IN","IS NOT NULL","SQL"];}static
function
connect($N,$V,#[\SensitiveParameter]
$E){$g=parent::connect($N,$V,$E);if(is_string($g)){if(function_exists('iconv')&&!is_utf8($g)&&strlen($jl=iconv("windows-1252","utf-8//IGNORE",$g))>strlen($g))$g=$jl;return$g;}$g->set_charset(charset($g));$g->query("SET sql_quote_show_create = 1, autocommit = 1");$g->flavor=(preg_match('~MariaDB~',$g->server_info)?'maria':'mysql');add_driver(DRIVER,($g->flavor=='maria'?"MariaDB":"MySQL"));return$g;}function
__construct(Db$g){parent::__construct($g);$this->types=['Numbers'=>["tinyint"=>3,"smallint"=>5,"mediumint"=>8,"int"=>10,"bigint"=>20,"decimal"=>66,"float"=>12,"double"=>21],'Date and time'=>["date"=>10,"datetime"=>19,"timestamp"=>19,"time"=>10,"year"=>4],'Strings'=>["char"=>255,"varchar"=>65535,"tinytext"=>255,"text"=>65535,"mediumtext"=>16777215,"longtext"=>4294967295],'Lists'=>["enum"=>65535,"set"=>64],'Binary'=>["bit"=>20,"binary"=>255,"varbinary"=>65535,"tinyblob"=>255,"blob"=>65535,"mediumblob"=>16777215,"longblob"=>4294967295],'Geometry'=>["geometry"=>0,"point"=>0,"linestring"=>0,"polygon"=>0,"multipoint"=>0,"multilinestring"=>0,"multipolygon"=>0,"geometrycollection"=>0],];$this->insertFunctions=["char"=>"md5/sha1/password/encrypt/uuid","binary"=>"md5/sha1","date|time"=>"now",];$this->editFunctions=[number_type()=>"+/-","date"=>"+ interval/- interval","time"=>"addtime/subtime","char|text"=>"concat",];if(min_version('5.7.8',10.2,$g))$this->types['Strings']["json"]=4294967295;if(min_version('',10.7,$g)){$this->types['Strings']["uuid"]=128;$this->insertFunctions['uuid']='uuid';}if(min_version('',10.5,$g)){$this->types['Network']["inet6"]=39;if(min_version('','10.10',$g))$this->types['Network']["inet4"]=15;}if(min_version(9,11.7,$g))$this->types['Numbers']["vector"]=16383;if(min_version(5.7,10.2,$g))$this->generated=["STORED","VIRTUAL"];}function
unconvertFunction(array$n){return(preg_match("~binary~",$n["type"])?"<code class='jush-sql'>UNHEX</code>":($n["type"]=="bit"?doc_link(['sql'=>'bit-value-literals.html'],"<code>b''</code>"):($n["type"]=="vector"?"<code class='jush-sql'>".($this->conn->flavor=='maria'?"VEC_FromText":"STRING_TO_VECTOR")."</code>":(preg_match("~geom|point|linestring|polygon~",$n["type"])?"<code class='jush-sql' title='SRID=4326;POINT(1 2)'>".(min_version(8)?"ST_":"")."GeomFromText</code>":""))));}function
insert($R,array$O){return($O?parent::insert($R,$O):queries("INSERT INTO ".table($R)." ()\nVALUES ()"));}function
insertUpdate($R,array$K,array$fk){$e=array_keys(reset($K));$ak="INSERT INTO ".table($R)." (".implode(", ",$e).") VALUES\n";$xo=[];foreach($e
as$x)$xo[$x]="$x = VALUES($x)";$Cm="\nON DUPLICATE KEY UPDATE ".implode(", ",$xo);$xo=[];$y=0;foreach($K
as$O){$Y="(".implode(", ",$O).")";if($xo&&(strlen($ak)+$y+strlen($Y)+strlen($Cm)>1e6)){if(!queries($ak.implode(",\n",$xo).$Cm))return
false;$xo=[];$y=0;}$xo[]=$Y;$y+=strlen($Y)+2;}return
queries($ak.implode(",\n",$xo).$Cm);}function
slowQuery($G,$nn){if(min_version('5.7.8','10.1.2')){if($this->conn->flavor=='maria')return"SET STATEMENT max_statement_time=$nn FOR $G";elseif(preg_match('~^(SELECT\b)(.+)~is',$G,$A))return"$A[1] /*+ MAX_EXECUTION_TIME(".($nn*1000).") */ $A[2]";}}function
convertColumn($u,array$n){if(preg_match("~binary~",$n["type"]))return"HEX($u)";if($n["type"]=="bit")return"BIN($u + 0)";if($n["type"]=="vector")return($this->conn->flavor=='maria'?"VEC_ToText":"VECTOR_TO_STRING")."($u)";if(preg_match("~geom|point|linestring|polygon~",$n["type"])){$ak=(min_version(8)?"ST_":"");$rm=$ak."SRID($u)";return"CONCAT(IF($rm, CONCAT('SRID=', $rm, ';'), ''), $ak"."AsWKT($u))";}return"";}function
convertSearch($u,array$X,array$n){return($this->convertColumn($u,$n)?:(preg_match('~'.text_type().'~',$n["type"])&&!preg_match("~^utf8~",$n["collation"])&&preg_match('~[\x80-\xFF]~',$X['val'])?"CONVERT($u USING ".charset($this->conn).")":$u));}function
typeName(\stdClass$n){$B=parent::typeName($n);if($B!=""){$Qn=["TINY"=>"tinyint","SHORT"=>"smallint","LONG"=>"int","INT24"=>"mediumint","LONGLONG"=>"bigint","NEWDECIMAL"=>"decimal","VAR_STRING"=>"varchar","STRING"=>"char",];return
idx($Qn,$B,strtolower($B));}$Qn=["decimal","tinyint","smallint","int","float","double",7=>"timestamp","bigint","mediumint","date","time","datetime","year",15=>"varchar","bit",242=>"vector",245=>"json","decimal","enum","set","tinytext","mediumtext","longtext","text","varchar","char","geometry",];$I=idx($Qn,$n->type,"");return($n->charsetnr==63?str_replace(["text","varchar","char"],["blob","varbinary","binary"],$I):$I);}function
quoteBinary($jl){return"X".q(bin2hex($jl));}function
md5($d,array$n){if(is_blob($n)||preg_match('~'.text_type().'~',$n["type"]))return"MD5(".(is_blob($n)||preg_match("~^utf8~",$n["collation"])?$d:"CONVERT($d USING ".charset($this->conn).")").")";}function
warnings(){$H=$this->conn->query("SHOW WARNINGS");if($H&&$H->num_rows){ob_start();print_select_result($H);return
ob_get_clean();}}function
errorLine($G){return(preg_match('~ at line (\d+)$~',$this->conn->error,$A)?(int)$A[1]:0);}function
tableHelp($B,$jg=false){$Yg=($this->conn->flavor=='maria');if(information_schema(DB))return
strtolower(str_replace("_","-",DB)."-".($Yg?"$B-table/":str_replace("_","-",$B)."-table.html"));if(DB=="sys")return($Yg?"sys-schema/":strtolower("sys-".str_replace("_","-",preg_replace('~^x\$~','',$B)).".html"));if(DB=="mysql")return($Yg?"mysql$B-table/":"system-schema.html");}function
partitionsInfo($R){$Ce="FROM information_schema.PARTITIONS WHERE TABLE_SCHEMA = ".q(DB)." AND TABLE_NAME = ".q($R);$H=$this->conn->query("SELECT PARTITION_METHOD, PARTITION_EXPRESSION, PARTITION_ORDINAL_POSITION $Ce ORDER BY PARTITION_ORDINAL_POSITION DESC LIMIT 1");$J=($H?$H->fetch_row():null);if(!$J)return[];$I=[];list($I["partition_by"],$I["partition"],$I["partitions"])=$J;$Bj=get_key_vals("SELECT PARTITION_NAME, PARTITION_DESCRIPTION $Ce AND PARTITION_NAME != '' ORDER BY PARTITION_ORDINAL_POSITION");$I["partition_names"]=array_keys($Bj);$I["partition_values"]=array_values($Bj);return$I;}function
checkConstraints($R){$I=parent::checkConstraints($R);return($this->conn->flavor=='maria'?$I:array_map('stripslashes',$I));}function
hasCStyleEscapes(){static$fb;if($fb===null){$mm=get_val("SHOW VARIABLES LIKE 'sql_mode'",1,$this->conn);$fb=(strpos($mm,'NO_BACKSLASH_ESCAPES')===false);}return$fb;}function
hasEstimatedRows(){return
true;}function
isSystem($k,$L=""){return
information_schema($k,$L)||in_array($k,["mysql","sys"]);}function
lineComment(){return"#|-- ";}function
engines(){$I=[];foreach(get_rows("SHOW ENGINES")as$J){if(preg_match("~YES|DEFAULT~",$J["Support"]))$I[]=$J["Engine"];}return$I;}function
indexAlgorithms(array$Km){return(preg_match('~^(MEMORY|NDB)$~',$Km["Engine"])?["HASH","BTREE"]:[]);}}function
idf_escape($u){return"`".str_replace("`","``",$u)."`";}function
table($u){return
idf_escape($u);}function
get_databases($se){$I=get_session("dbs");if($I===null){$G="SELECT SCHEMA_NAME FROM information_schema.SCHEMATA ORDER BY SCHEMA_NAME";$tm=microtime(true);$I=($se?slow_query($G):get_vals($G));if(microtime(true)-$tm>0.1){restart_session();set_session("dbs",$I);stop_session();}}return$I;}function
limit($G,$Z,$z,$xi=0,$Cl=" "){return" $G$Z".($z?$Cl."LIMIT $z".($xi?" OFFSET $xi":""):"");}function
limit1($R,$G,$Z,$Cl="\n"){return
limit($G,$Z,1,0,$Cl);}function
db_collation($k,array$Ib){static$I;if($I===null)$I=get_key_vals("SELECT SCHEMA_NAME, DEFAULT_COLLATION_NAME FROM information_schema.SCHEMATA");return$I[$k];}function
logged_user(){return
get_val("SELECT CURRENT_USER()");}function
tables_list(){return
get_key_vals("SELECT TABLE_NAME, TABLE_TYPE FROM information_schema.TABLES WHERE TABLE_SCHEMA = DATABASE() ORDER BY TABLE_NAME");}function
count_tables(array$j){$I=[];foreach($j
as$k)$I[$k]=count(get_vals("SHOW TABLES IN ".idf_escape($k)));return$I;}function
table_status($B="",$Yd=false){$I=[];$G="SELECT ENGINE AS Engine, TABLE_NAME AS Name, TABLE_COMMENT AS Comment FROM information_schema.TABLES WHERE TABLE_SCHEMA = DATABASE() ".($B!=""?"AND TABLE_NAME = ".q($B):"ORDER BY Name");$L=[];foreach(($Yd?[]:get_rows($G))as$J)$L[$J["Name"]]=$J;$ek=null;foreach(get_rows($Yd?$G:"SHOW TABLE STATUS".($B!=""?" LIKE ".q(addcslashes($B,"%_\\")):""))as$J){$fj=idx($L,$J["Name"]);if($fj){if($J["Comment"]!==$fj["Comment"]&&$J["Comment"]!==$ek)$J["Error"]=$J["Comment"];$ek=$J["Comment"];$J["Comment"]=$fj["Comment"];$J["Engine"]=$fj["Engine"];}if($J["Engine"]=="InnoDB")$J["Comment"]=preg_replace('~(?:(.+); )?InnoDB free: .*~','\1',$J["Comment"]);if(!isset($J["Engine"]))$J["Comment"]="";if($B!="")$J["Name"]=$B;$I[$J["Name"]]=$J;}return$I;}function
is_view(array$S){return$S["Engine"]===null;}function
fk_support(array$S){return
preg_match('~InnoDB|IBMDB2I'.(min_version(5.6)?'|NDB':'').'~i',$S["Engine"]);}function
parse_type($Fe){preg_match('~^([^( ]+)(?:\((.+)\))?( unsigned)?( zerofill)?$~',$Fe,$A);return[$A[1],$A[2],ltrim($A[3].$A[4])];}function
fields($R){$Yg=(connection()->flavor=='maria');$I=[];foreach(get_rows("SELECT * FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ".q($R)." ORDER BY ORDINAL_POSITION")as$J){$n=$J["COLUMN_NAME"];$U=$J["COLUMN_TYPE"];$Ke=$J["GENERATION_EXPRESSION"];$Vd=$J["EXTRA"];preg_match('~^(VIRTUAL|PERSISTENT|STORED)~',$Vd,$Je);list($Pn,$y,$ao)=parse_type($U);$l=$J["COLUMN_DEFAULT"];$Dc=false;if($l!=""){$yk=$Yg;if($Yg)$Dc=!preg_match("~^('(?:[^'\\\\]|\\\\.|'')*'|NULL|[-+]?[\\d.]+)$~s",$l);elseif(preg_match('~text|json~',$Pn)||preg_match('~\bDEFAULT_GENERATED\b~',$Vd)){$l=stripslashes($l);$yk=preg_match("~^(_\\w+)?('(?:[^'\\\\]|\\\\.|'')*')$~s",$l,$A);if($yk)$l=$A[2];else$Dc=true;}elseif(preg_match("~^[bx]'[\\da-f]*'$~i",$l))$Dc=true;if($yk)$l=($l=="NULL"?null:(preg_match("~^'.*'$~s",$l)?stripslashes(idf_unescape($l)):$l));if(preg_match('~binary~',$Pn)&&preg_match("~^(?:0x(\\w*)|x'(\\w*)')$~",$l,$A)){$l=pack("H*",$A[1].idx($A,2));$Dc=false;}}$I[$n]=["field"=>$n,"full_type"=>$U,"type"=>$Pn,"length"=>$y,"unsigned"=>$ao,"default"=>($Je?($Yg?$Ke:stripslashes($Ke)):$l),"default_sql"=>(!$Je&&$Dc),"null"=>($J["IS_NULLABLE"]=="YES"),"auto_increment"=>($Vd=="auto_increment"),"on_update"=>(preg_match('~\bon update current_timestamp\b~i',$Vd)?"CURRENT_TIMESTAMP":""),"collation"=>$J["COLLATION_NAME"],"privileges"=>array_flip(explode(",","$J[PRIVILEGES],where,order")),"comment"=>$J["COLUMN_COMMENT"],"primary"=>($J["COLUMN_KEY"]=="PRI"),"generated"=>($Je[1]=="PERSISTENT"?"STORED":$Je[1]),"srid"=>$J["SRS_ID"],];}return$I;}function
indexes($R,$h=null){$I=[];foreach(get_rows("SHOW INDEX FROM ".table($R),$h)as$J){$B=$J["Key_name"];$I[$B]["type"]=($B=="PRIMARY"?"PRIMARY":($J["Index_type"]=="FULLTEXT"?"FULLTEXT":($J["Non_unique"]?(preg_match('~^(SPATIAL|VECTOR)$~',$J["Index_type"])?$J["Index_type"]:"INDEX"):"UNIQUE")));$I[$B]["columns"][]=$J["Column_name"];$I[$B]["lengths"][]=($J["Index_type"]=="SPATIAL"?null:$J["Sub_part"]);$I[$B]["descs"][]=null;$I[$B]["algorithm"]=$J["Index_type"];}return$I;}function
foreign_keys($R){static$Jj='(?:`(?:[^`]|``)+`|"(?:[^"]|"")+")';$I=[];$kc=get_val("SHOW CREATE TABLE ".table($R),1);if($kc){preg_match_all("~CONSTRAINT ($Jj) FOREIGN KEY ?\\(((?:$Jj,? ?)+)\\) REFERENCES ($Jj)(?:\\.($Jj))? \\(((?:$Jj,? ?)+)\\)(?: ON DELETE (".driver()->onActions."))?(?: ON UPDATE (".driver()->onActions."))?~",$kc,$bh,PREG_SET_ORDER);foreach($bh
as$A){preg_match_all("~$Jj~",$A[2],$em);preg_match_all("~$Jj~",$A[5],$cn);$I[idf_unescape($A[1])]=["db"=>idf_unescape($A[4]!=""?$A[3]:$A[4]),"table"=>idf_unescape($A[4]!=""?$A[4]:$A[3]),"source"=>array_map('Adminer\idf_unescape',$em[0]),"target"=>array_map('Adminer\idf_unescape',$cn[0]),"on_delete"=>($A[6]?:"RESTRICT"),"on_update"=>($A[7]?:"RESTRICT"),];}}return$I;}function
view($B){return["select"=>preg_replace('~^(?:[^`]|`[^`]*`)*\s+AS\s+~isU','',get_val("SHOW CREATE VIEW ".table($B),1))];}function
collations(){$I=[];foreach(get_rows("SHOW COLLATION")as$J)$I[$J["Charset"]][]=$J["Collation"];ksort($I);foreach($I
as$x=>$X)sort($I[$x]);return$I;}function
information_schema($k,$L=""){return($k=="information_schema")||(min_version(5.5)&&$k=="performance_schema");}function
error(){return
h(preg_replace('~^You have an error.*syntax to use~U',"Syntax error",connection()->error));}function
create_database($k,$Hb){return
queries("CREATE DATABASE ".idf_escape($k).($Hb?" COLLATE ".q($Hb):""));}function
drop_databases(array$j){$I=apply_queries("DROP DATABASE",$j,'Adminer\idf_escape');restart_session();set_session("dbs",null);return$I;}function
rename_database($B,$Hb){$I=false;if(create_database($B,$Hb)){$T=[];$Bo=[];foreach(tables_list()as$R=>$U){if($U=='VIEW')$Bo[]=$R;else$T[]=$R;}$I=(!$T&&!$Bo)||move_tables($T,$Bo,$B);drop_databases($I?[DB]:[]);}return$I;}function
auto_increment(){$Ma=" PRIMARY KEY";if($_GET["create"]!=""&&$_POST["auto_increment_col"]){foreach(indexes($_GET["create"])as$v){if(in_array($_POST["fields"][$_POST["auto_increment_col"]]["orig"],$v["columns"],true)){$Ma="";break;}if($v["type"]=="PRIMARY")$Ma=" UNIQUE";}}return" AUTO_INCREMENT$Ma";}function
alter_table($R,$B,array$o,array$ue,$f,$xd,$Hb,$La,$Aj){$b=[];foreach($o
as$n){if($n[1]){$l=$n[1][3];if(preg_match('~ GENERATED~',$l)){$n[1][3]=(connection()->flavor=='maria'?"":$n[1][2]);$n[1][2]=$l;}$b[]=($R!=""?($n[0]!=""?"CHANGE ".idf_escape($n[0]):"ADD"):" ")." ".implode($n[1]).($R!=""?$n[2]:"");}else$b[]="DROP ".idf_escape($n[0]);}$b=array_merge($b,$ue);$P=($f!==null?" COMMENT=".q($f):"").($xd?" ENGINE=".q($xd):"").($Hb?" COLLATE ".q($Hb):"").($La!=""?" AUTO_INCREMENT=$La":"");if($Aj){$Bj=[];if($Aj["partition_by"]=='RANGE'||$Aj["partition_by"]=='LIST'){foreach($Aj["partition_names"]as$x=>$X){$Y=$Aj["partition_values"][$x];$Bj[]="\n  PARTITION ".idf_escape($X)." VALUES ".($Aj["partition_by"]=='RANGE'?"LESS THAN":"IN").($Y!=""?" ($Y)":" MAXVALUE");}}$P
.="\nPARTITION BY $Aj[partition_by]($Aj[partition])";if($Bj)$P
.=" (".implode(",",$Bj)."\n)";elseif($Aj["partitions"])$P
.=" PARTITIONS ".(+$Aj["partitions"]);}elseif($Aj===null)$P
.="\nREMOVE PARTITIONING";if($R=="")return
queries("CREATE TABLE ".table($B)." (\n".implode(",\n",$b)."\n)$P");if($R!=$B)$b[]="RENAME TO ".table($B);if($P)$b[]=ltrim($P);return($b?queries("ALTER TABLE ".table($R)."\n".implode(",\n",$b)):true);}function
alter_indexes($R,$b){$ob=[];foreach($b
as$X)$ob[]=($X[2]=="DROP"?"\nDROP INDEX ".idf_escape($X[1]):"\nADD $X[0] ".($X[0]=="PRIMARY"?"KEY ":"").($X[1]!=""?idf_escape($X[1])." ":"")."(".implode(", ",$X[2]).")");return
queries("ALTER TABLE ".table($R).implode(",",$ob));}function
truncate_tables(array$T){return
apply_queries("TRUNCATE TABLE",$T);}function
drop_views(array$Bo){return
queries("DROP VIEW ".implode(", ",array_map('Adminer\table',$Bo)));}function
drop_tables(array$T){return
queries("DROP TABLE ".implode(", ",array_map('Adminer\table',$T)));}function
move_tables(array$T,array$Bo,$cn){$Nk=[];foreach($T
as$R)$Nk[]=table($R)." TO ".idf_escape($cn).".".table($R);if(!$Nk||queries("RENAME TABLE ".implode(", ",$Nk))){$Hc=[];foreach($Bo
as$R)$Hc[table($R)]=view($R);connection()->select_db($cn);$k=idf_escape(DB);foreach($Hc
as$B=>$Ao){if(!queries("CREATE VIEW $B AS ".str_replace(" $k."," ",$Ao["select"]))||!queries("DROP VIEW $k.$B"))return
false;}return
true;}return
false;}function
copy_tables(array$T,array$Bo,$cn){queries("SET sql_mode = 'NO_AUTO_VALUE_ON_ZERO'");foreach($T
as$R){$B=($cn==DB?table("copy_$R"):idf_escape($cn).".".table($R));if(($_POST["overwrite"]&&!queries("\nDROP TABLE IF EXISTS $B"))||!queries("CREATE TABLE $B LIKE ".table($R))||!queries("INSERT INTO $B SELECT * FROM ".table($R)))return
false;foreach(get_rows("SHOW TRIGGERS LIKE ".q(addcslashes($R,"%_\\")))as$J){$Fn=$J["Trigger"];list($Hd,$si)=trigger_event($J);if(!queries("CREATE TRIGGER ".($cn==DB?idf_escape("copy_$Fn"):idf_escape($cn).".".idf_escape($Fn))." $J[Timing] $Hd".($si!=""?" $si":"")." ON $B FOR EACH ROW\n$J[Statement];"))return
false;}}foreach($Bo
as$R){$B=($cn==DB?table("copy_$R"):idf_escape($cn).".".table($R));$Ao=view($R);if(($_POST["overwrite"]&&!queries("DROP VIEW IF EXISTS $B"))||!queries("CREATE VIEW $B AS $Ao[select]"))return
false;}return
true;}function
trigger_event(array$J){$Jd=explode(",",$J["Event"]);$I=[];foreach(["DELETE","INSERT","UPDATE"]as$Hd){if(in_array($Hd,$Jd))$I[]=$Hd;}$I=implode(" OR ",$I);if(in_array("UPDATE",$Jd)&&min_version('','12.0.1')&&preg_match('~\s(?:BEFORE|AFTER)\s+(.+?)\s+ON\s~is',get_val("SHOW CREATE TRIGGER ".idf_escape($J["Trigger"]),2),$A)&&preg_match('~\bOF\s+(.+)~is',$A[1],$si))return["$I OF",$si[1]];return[$I,""];}function
trigger($B,$R){if($B=="")return[];$K=get_rows("SHOW TRIGGERS WHERE `Trigger` = ".q($B));$I=reset($K);if($I)list($I["Event"],$I["Of"])=trigger_event($I);return($I?:[]);}function
triggers($R){$I=[];foreach(get_rows("SHOW TRIGGERS LIKE ".q(addcslashes($R,"%_\\")))as$J){list($Hd)=trigger_event($J);$I[$J["Trigger"]]=[$J["Timing"],$Hd];}return$I;}function
trigger_options(){return["Timing"=>["BEFORE","AFTER"],"Event"=>(min_version('','12.0.1')?["INSERT","UPDATE","UPDATE OF","DELETE","INSERT OR UPDATE","INSERT OR UPDATE OF","DELETE OR INSERT","DELETE OR UPDATE","DELETE OR UPDATE OF","DELETE OR INSERT OR UPDATE","DELETE OR INSERT OR UPDATE OF",]:["INSERT","UPDATE","DELETE"]),"Type"=>["FOR EACH ROW"],];}function
routine($B,$U){$K=get_rows("SELECT PARAMETER_NAME, DTD_IDENTIFIER, PARAMETER_MODE, COLLATION_NAME".(support("routine_default")?", PARAMETER_DEFAULT":"")."
FROM information_schema.PARAMETERS
WHERE SPECIFIC_SCHEMA = DATABASE() AND ROUTINE_TYPE = '$U' AND SPECIFIC_NAME = ".q($B)."
ORDER BY ORDINAL_POSITION");$o=[];foreach($K
as$J){$Fe=$J["DTD_IDENTIFIER"];list($Pn,$y,$ao)=parse_type($Fe);$o[]=["field"=>$J["PARAMETER_NAME"],"type"=>$Pn,"length"=>$y,"unsigned"=>$ao,"null"=>true,"full_type"=>$Fe,"inout"=>($U=="FUNCTION"?"":$J["PARAMETER_MODE"]),"collation"=>$J["COLLATION_NAME"],"default"=>$J["PARAMETER_DEFAULT"],];}$I=connection()->query("SELECT
	ROUTINE_COMMENT comment,
	ROUTINE_DEFINITION definition,
	LOWER(EXTERNAL_LANGUAGE) language,
	IF(DEFINER = CURRENT_USER(), '', DEFINER) definer,
	IF(IS_DETERMINISTIC = 'YES', 'DETERMINISTIC', 'NOT DETERMINISTIC') is_deterministic,
	SQL_DATA_ACCESS data_access,
	CONCAT('SQL SECURITY ', SECURITY_TYPE) security
FROM information_schema.ROUTINES
WHERE ROUTINE_SCHEMA = DATABASE() AND ROUTINE_TYPE = '$U' AND ROUTINE_NAME = ".q($B))->fetch_assoc();if(!$I)return[];if($I['language']!='javascript'&&preg_match('~^[^\'"]+(?=[\'"])~',$I['definition'],$A)){$i=get_val("SHOW CREATE $U ".idf_escape($B),2);$F=strpos($i,"\n$A[0]");if($F)$I['definition']=substr($i,$F+1);}$I['options']=["DEFINER"=>$I['definer'],"DETERMINISTIC"=>$I['is_deterministic'],"SQL_DATA_ACCESS"=>$I['data_access'],"SQL_SECURITY"=>$I['security'],"COMMENT"=>$I['comment'],];if($o&&$o[0]['field']=='')$I['returns']=array_shift($o);$I['fields']=$o;return$I;}function
routines(){return
get_rows("SELECT SPECIFIC_NAME, ROUTINE_NAME, ROUTINE_TYPE, DTD_IDENTIFIER FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA = DATABASE()");}function
routine_languages(){return(min_version(9,99)?["sql"=>"sql","javascript"=>"js"]:[]);}function
routine_options($al){return["DEFINER"=>[],"DETERMINISTIC"=>["NOT DETERMINISTIC","DETERMINISTIC"],"SQL_DATA_ACCESS"=>["CONTAINS SQL","NO SQL","READS SQL DATA","MODIFIES SQL DATA"],"SQL_SECURITY"=>["SQL SECURITY DEFINER","SQL SECURITY INVOKER"],"COMMENT"=>[],];}function
routine_id($B,array$J){return
idf_escape($B);}function
last_id($H){return
get_val("SELECT LAST_INSERT_ID()");}function
explain(Db$g,$G){return$g->query("EXPLAIN ".(min_version(5.7)?"":"PARTITIONS ").$G);}function
found_rows(array$S,array$Z){return($Z||$S["Engine"]!="InnoDB"?null:$S["Rows"]);}function
create_sql($R,$La,$Am){$I=get_val("SHOW CREATE TABLE ".table($R),1);$I=preg_replace('~(?<=^CREATE TABLE )`(?:[^`]|``)+`~',addcslashes(table($R),'\\$'),$I);if(!$La)$I=preg_replace('~(\n\)[^\n]*?) AUTO_INCREMENT=\d+~','\1',$I);return$I;}function
truncate_sql($R){return"TRUNCATE ".table($R);}function
use_sql($wc,$Am=""){$B=idf_escape($wc);$I="";if(preg_match('~CREATE~',$Am)&&($i=get_val("SHOW CREATE DATABASE $B",1))){set_utf8mb4($i);if($Am=="DROP+CREATE")$I="DROP DATABASE IF EXISTS $B;\n";$I
.="$i;\n";}return$I."USE $B";}function
trigger_sql($R){$I="";foreach(get_rows("SHOW TRIGGERS LIKE ".q(addcslashes($R,"%_\\")),null,"-- ")as$J){list($J["Event"],$J["Of"])=trigger_event($J);$I
.="\n".create_trigger(" ON ".table($J["Table"]),$J+["Type"=>"FOR EACH ROW"]).";\n";}return$I;}function
show_variables(){return
get_rows("SHOW VARIABLES");}function
show_status(){return
get_rows("SHOW STATUS");}function
process_list(){return
get_rows("SHOW FULL PROCESSLIST");}function
convert_field(array$n){return
driver()->convertColumn(idf_escape($n["field"]),$n);}function
unconvert_field(array$n,$I){if(preg_match("~binary~",$n["type"]))$I="UNHEX($I)";if($n["type"]=="bit")$I="CONVERT(b$I, UNSIGNED)";if($n["type"]=="vector")$I=(connection()->flavor=='maria'?"VEC_FromText":"STRING_TO_VECTOR")."($I)";if(preg_match("~geom|point|linestring|polygon~",$n["type"])){$rm=+$n["srid"];if(preg_match("~^'SRID=(\\d+);(.*)~is",$I,$A)){$rm=$A[1];$I="'$A[2]";}$I=(min_version(8)?"ST_":"")."GeomFromText($I, $rm)";}return$I;}function
support($Zd){return
preg_match('~^(comment|columns|copy|database|drop_col|dump|event|indexes|kill|privileges|move_col|procedure|processlist|routine|sql|status|table|trigger|variables|view'.(min_version(8)?'|descidx':'').(min_version('8.0.16','10.2.1')?'|check':'').(min_version(8,99)?'|fast_status':'').(min_version(99,'11.8')?'|routine_default':'').')$~',$Zd);}function
kill_process($t){return
queries("KILL ".number($t));}function
max_connections(){return
get_val("SELECT @@max_connections");}function
types($Ud=false){return[];}function
type_values($t){return"";}function
type_definition($t){return["kind"=>"","definition"=>""];}function
schemas(){return[];}function
get_schema(){return"";}function
set_schema($L,$h=null){return
true;}function
schema_comment($L){return"";}function
set_schema_comment($L,$f){return
true;}}define('Adminer\JUSH',Driver::$jush);define('Adminer\SERVER',"".$_GET[DRIVER]);define('Adminer\DB',"$_GET[db]");define('Adminer\ME',preg_replace('~\?.*~','',relative_uri()).'?'.(sid()?SID.'&':'').($_GET["ext"]?"ext=".url_escape($_GET["ext"]).'&':'').(isset($_GET[DRIVER])?DRIVER."=".url_escape(SERVER).'&':'').(isset($_GET["username"])?"username=".url_escape($_GET["username"]).'&':'').(isset($_GET["db"])?'db='.url_escape(DB).'&'.(isset($_GET["ns"])?"ns=".url_escape($_GET["ns"])."&":""):''));if(isset($_GET["manifest"])){header("Content-Type: application/manifest+json; charset=utf-8");header("Cache-Control: no-cache");echo
json_encode(adminer()->manifest(),JSON_UNESCAPED_SLASHES|JSON_UNESCAPED_UNICODE);exit;}function
page_header($pn,$m="",$bb=[],$qn="",$ki=false,$Zc=""){if($ki){header("HTTP/1.1 404 Not Found");$m=($m?:'Not found.');}page_headers();if(is_ajax()&&$m){page_messages($m);exit;}if(!ob_get_level())ob_start('ob_gzhandler',4096);$rn=$pn.($qn!=""?": $qn":"");$sn=strip_tags($rn.(SERVER!=""&&SERVER!="localhost"?h(" - ".SERVER):"")." - ".adminer()->name());echo'<!DOCTYPE html>
<html lang=\'en\' dir=\'ltr\' class=\'ltr nojs\'>
<meta http-equiv="Content-Type" content="text/html; charset=utf-8">
<meta name="robots" content="noindex">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>',$sn,'</title>
<link rel="stylesheet" href="',h(preg_replace("~\\?.*~","",ME)."?file=default.css&version=6.3.3+156be92a"),'">
';$oc=adminer()->css();if(is_int(key($oc)))$oc=array_fill_keys($oc,'light');$bf=in_array('light',$oc)||in_array('',$oc);$Ye=in_array('dark',$oc)||in_array('',$oc);$sc=($bf?($Ye?null:false):($Ye?:null));$qh=" media='(prefers-color-scheme: dark)'";if($sc!==false)echo"<link rel='stylesheet'".($sc?"":$qh)." href='".h(preg_replace("~\\?.*~","",ME)."?file=dark.css&version=6.3.3+156be92a")."'>\n";echo"<meta name='color-scheme' content='".($sc===null?"light dark":($sc?"dark":"light"))."'>\n",script_src(preg_replace("~\\?.*~","",ME)."?file=functions.js&version=6.3.3+156be92a");if(adminer()->head($sc))echo"<link rel='icon' href='data:image/gif;base64,"."R0lGODlhEAAQAJEAAAQCBPz+/PwCBAROZCH5BAEAAAAALAAAAAAQABAAAAI2hI+pGO1rmghihiUdvUBnZ3XBQA7f05mOak1RWXrNq5nQWHMKvuoJ37BhVEEfYxQzHjWQ5qIAADs='>\n","<link rel='apple-touch-icon' href='".h(preg_replace("~\\?.*~","",ME)."?file=logo.svg&version=6.3.3+156be92a")."'>\n";if(adminer()->manifest())echo"<link rel='manifest' href='".h(preg_replace('~\?.*~','',ME)."?manifest=")."' crossorigin='use-credentials'>\n";foreach($oc
as$ho=>$Fh){$c=($Fh=='dark'&&!$sc?$qh:($Fh=='light'&&$Ye?" media='(prefers-color-scheme: light)'":""));echo"<link rel='stylesheet'$c href='".h($ho)."'>\n";}echo"\n<body class='";adminer()->bodyClass();echo"'>\n",script((isset($_COOKIE["adminer_version"])||!adminer()->verifyVersion()?"":"onload = partial(verifyVersion, '".VERSION."');\n")."
const offlineMessage = '".js_escape('You are offline.')."';
const numberFormat = '".js_escape('#,##0')."';
const numberDigits = '".js_escape('0123456789')."';
const urlSeparators = '".js_escape(ini_get("arg_separator.input"))."';"),"<div id='help' class='jush-".JUSH." jsonly hidden'".on('mouseover','helpKeep').on('mouseout','helpMouseout')."></div>\n",($bb!==null?"<div aria-owns='breadcrumb jump-form'></div>\n":""),"<div id='content' role='main'>\n","<span id='menuopen' class='jsonly'".on('click','menuToggle')."><button title='".'Menu'."' class='icon icon-move' aria-expanded='false'></button></span>\n";if($bb!==null){$ng=(class_exists('Adminer\Db')&&connection());$_=substr(preg_replace('~\b(username|db|ns)=[^&]*&~','',ME),0,-1);echo'<p id="breadcrumb" role="navigation">'.($ng?jump_input():'').'<a href="'.h($_?:".").'">'.get_driver(DRIVER).'</a> » ';$_=substr(preg_replace('~&(db|ns)=[^&]*~','',ME),0,-1);$N=adminer()->serverName(SERVER);$N=($N!=""?$N:'Server');if($bb===false)echo"$N\n";else{echo"<a href='".h($_.(DB!=""&&support("single_db")?"&db=":""))."' accesskey='1' title='Alt+Shift+1'>$N</a> » ";$tl="";if(is_string($bb)){$tl=$bb;$bb=[];}if($_GET["ns"]!=""||(DB!=""&&is_array($bb))){$yc="$_&db=".url_escape(DB).(support("scheme")?"&ns=":"").(support("single_table")?"&select=":"");echo'<a href="'.h($yc.($_GET["ns"]==""?$tl:"")).'">'.h(DB).'</a> » ';}if(is_array($bb)){if($_GET["ns"]!="")echo'<a href="'.h(substr(ME,0,-1).$tl).'">'.h($_GET["ns"]).'</a> » ';foreach($bb
as$x=>$X){$Kc=(is_array($X)?$X[1]:h($X));if($Kc!="")echo"<a href='".h(ME."$x=").url_escape(is_array($X)?$X[0]:$X)."'>$Kc</a> » ";}}echo"$pn\n";}if($ng){echo"<form id='jump-form'>\n";hidden_fields_get();echo(DB!=""?input_hidden("db",DB):""),(isset($_GET["ns"])?input_hidden("ns",$_GET["ns"]):""),"</form>\n",script("jumpSetup();");}}echo"<h2 id='title'>$rn$Zc</h2>\n","<div id='ajaxstatus' role='status' class='jsonly'></div>\n";restart_session();page_messages($m);adminer()->serviceWorker();$j=&get_session("dbs");if(DB!=""&&$j&&!in_array(DB,$j,true))$j=null;stop_session();define('Adminer\PAGE_HEADER',1);ob_flush();flush();if($ki){page_footer($ki===true?"":$ki);exit;}}function
service_worker(){$Jk=has_passwords();$Eb=($Jk?"navigator.serviceWorker.register('".js_escape(preg_replace('~\?.*~','',ME)."?file=worker.js&version=6.3.3+156be92a")."', {scope: location.pathname}).catch(() => {});":"navigator.serviceWorker.getRegistration().then(registration => registration && registration.unregister());
	caches.keys().then(keys => keys.forEach(key => key.startsWith('adminer-') && caches.delete(key)));");echo
script("if (navigator.serviceWorker) {\n\t$Eb\n}");}function
has_passwords(){foreach((array)$_SESSION["pwds"]as$Ql){foreach($Ql
as$ro){foreach($ro
as$E){if($E!==null)return
true;}}}return
false;}function
page_headers(){header("Content-Type: text/html; charset=utf-8");header("Cache-Control: no-cache");header("X-Frame-Options: deny");header("X-XSS-Protection: 0");header("X-Content-Type-Options: nosniff");header("Referrer-Policy: origin-when-cross-origin");foreach(adminer()->csp(csp())as$nc){$gf=[];foreach($nc
as$x=>$X)$gf[]="$x $X";header("Content-Security-Policy: ".implode("; ",$gf));}adminer()->headers();}function
csp(){return[["script-src"=>"'self' 'unsafe-inline' 'nonce-".get_nonce()."' 'strict-dynamic'","connect-src"=>"'self' https://www.adminer.org","frame-src"=>"https://www.adminer.org","object-src"=>"'none'","base-uri"=>"'none'","form-action"=>"'self'",],];}function
design_checksums(){$no=[];foreach(array_keys(adminer()->css())as$ho)$no[preg_replace('~\?.*~','',$ho)]=true;$I=[];foreach(["adminer.css","adminer-dark.css"]as$p){if($no[$p]&&file_exists($p)){preg_match('~^/\* Adminer design ([-\w]+) \*/~',file_get_contents($p),$A);$I[$p]=[(string)$A[1],Plugins::checksum($p)];}}return$I;}function
official_design_checksums(){return['adminer-dark/adminer-dark.css'=>'a26bcd7b','brade/adminer.css'=>'be4161f0','bueltge/adminer.css'=>'1a8f00b4','cpanel/adminer.css'=>'59ce604e','dracula/adminer-dark.css'=>'cfaf61dd','esterka/adminer.css'=>'1f805f36','flat/adminer.css'=>'49a61af9','galkaev/adminer-dark.css'=>'16c46f94','haeckel/adminer.css'=>'147a3565','hever/adminer.css'=>'c9d1d11c','konya/adminer.css'=>'2b409696','lavender-light/adminer.css'=>'bf03f5d7','lucas-sandery/adminer.css'=>'6596353','mancave/adminer-dark.css'=>'d9169f12','mvt/adminer.css'=>'ebd3afdc','nette/adminer.css'=>'a8babfc5','ng9/adminer.css'=>'488583cf','nicu/adminer.css'=>'bded6cdf','pappu687/adminer.css'=>'b58d128c','paranoiq/adminer.css'=>'64d27e5','pepa-linha/adminer.css'=>'baf25f0','pokorny/adminer.css'=>'ee9eea6d','price/adminer.css'=>'81be9a85','rmsoft/adminer.css'=>'6cd4a237','rmsoft_blue-dark/adminer.css'=>'32102a8','rmsoft_blue/adminer.css'=>'7d8d5b18','win98/adminer.css'=>'d20077a7',];}function
version_iframe(){return(isset($_COOKIE["adminer_version"])||!adminer()->verifyVersion()?"":"<noscript><iframe sandbox src='https://www.adminer.org/version/?current=".VERSION."&amp;noscript=1'></iframe></noscript>");}function
get_nonce(){static$ji;if(!$ji)$ji=base64_encode(rand_string());return$ji;}function
page_messages($m){$go=preg_replace('~^[^?]*~','',$_SERVER["REQUEST_URI"]);$xh=idx($_SESSION["messages"],$go);if($xh){echo"<div class='message'>".implode("</div>\n<div class='message'>",$xh)."</div>".script("messagesPrint();");unset($_SESSION["messages"][$go]);}if($m)echo"<div class='error'>$m</div>\n";if(adminer()->error)echo"<div class='error'>".adminer()->error."</div>\n";}function
page_footer($Eh=""){echo"</div>\n\n<div id='foot' class='foot'>\n<div id='menu' role='navigation' aria-label='".'Menu'."'>\n";adminer()->navigation($Eh);echo"</div>\n";if($Eh!="auth")echo'<form method="post">
<p class="logout">
<span title="Username">',h($_GET["username"])."\n",'</span>
<input type=\'submit\' name=\'logout\' value=\'Logout\' id=\'logout\'>
',adminer()->donation()."\n",input_token(),'</form>
';echo"</div>\n\n",script("setupSubmitHighlight(document);");}function
int32($Oh){while($Oh>=2147483648)$Oh-=4294967296;while($Oh<=-2147483649)$Oh+=4294967296;return(int)$Oh;}function
long2str(array$W,$Do){$jl='';foreach($W
as$X)$jl
.=pack('V',$X);if($Do)return
substr($jl,0,end($W));return$jl;}function
str2long($jl,$Do){$W=array_values(unpack('V*',str_pad($jl,4*ceil(strlen($jl)/4),"\0")));if($Do)$W[]=strlen($jl);return$W;}function
xxtea_mx($Po,$Oo,$Dm,$pg){return
int32((($Po>>5&0x7FFFFFF)^$Oo<<2)+(($Oo>>3&0x1FFFFFFF)^$Po<<4))^int32(($Dm^$Oo)+($pg^$Po));}function
encrypt_string($ym,$x){if($ym=="")return"";$x=array_values(unpack("V*",pack("H*",md5($x))));$W=str2long($ym,true);$Oh=count($W)-1;$Po=$W[$Oh];$Oo=$W[0];$qk=floor(6+52/($Oh+1));$Dm=0;while($qk-->0){$Dm=int32($Dm+0x9E3779B9);$kd=$Dm>>2&3;for($mj=0;$mj<$Oh;$mj++){$Oo=$W[$mj+1];$Nh=xxtea_mx($Po,$Oo,$Dm,$x[$mj&3^$kd]);$Po=int32($W[$mj]+$Nh);$W[$mj]=$Po;}$Oo=$W[0];$Nh=xxtea_mx($Po,$Oo,$Dm,$x[$mj&3^$kd]);$Po=int32($W[$Oh]+$Nh);$W[$Oh]=$Po;}return
long2str($W,false);}function
decrypt_string($ym,$x){if($ym=="")return"";if(!$x)return
false;$x=array_values(unpack("V*",pack("H*",md5($x))));$W=str2long($ym,false);$Oh=count($W)-1;$Po=$W[$Oh];$Oo=$W[0];$qk=floor(6+52/($Oh+1));$Dm=int32($qk*0x9E3779B9);while($Dm){$kd=$Dm>>2&3;for($mj=$Oh;$mj>0;$mj--){$Po=$W[$mj-1];$Nh=xxtea_mx($Po,$Oo,$Dm,$x[$mj&3^$kd]);$Oo=int32($W[$mj]-$Nh);$W[$mj]=$Oo;}$Po=$W[$Oh];$Nh=xxtea_mx($Po,$Oo,$Dm,$x[$mj&3^$kd]);$Oo=int32($W[0]-$Nh);$W[0]=$Oo;$Dm=int32($Dm-0x9E3779B9);}return
long2str($W,true);}$Mj=[];if($_COOKIE["adminer_permanent"]){foreach(explode(" ",$_COOKIE["adminer_permanent"])as$X){list($x)=explode(":",$X);$Mj[$x]=$X;}}function
add_invalid_login(){$Ta=get_temp_dir()."/adminer-invalid";foreach(glob("$Ta*")?:[$Ta]as$p){$_e=file_open_lock($p);if($_e)break;}if(!$_e)$_e=file_open_lock("$Ta-".rand_string());if(!$_e)return;$bg=json_decode(stream_get_contents($_e),true);$mn=time();if($bg){foreach($bg
as$cg=>$X){if($X[0]<$mn)unset($bg[$cg]);}}$Zf=&$bg[adminer()->bruteForceKey()];if(!$Zf)$Zf=[$mn+30*60,0];$Zf[1]++;file_write_unlock($_e,json_encode($bg));}function
check_invalid_login(array&$Mj){$bg=[];foreach(glob(get_temp_dir()."/adminer-invalid*")as$p){$_e=file_open_lock($p);if($_e){$bg=json_decode(stream_get_contents($_e),true);file_unlock($_e);break;}}$x=adminer()->bruteForceKey();$Zf=idx($bg,$x,[]);$ii=($Zf[1]>29?$Zf[0]-time():0);if($ii>0){$m=lang_format(['Too many unsuccessful logins, try again in %d minute.','Too many unsuccessful logins, try again in %d minutes.'],ceil($ii/60));if($_SERVER["HTTP_X_FORWARDED_FOR"]!=""&&$x==$_SERVER["REMOTE_ADDR"])$m
.='<br>'.sprintf('Use the %s <a%s>plugin</a> if Adminer runs behind a reverse proxy.','<b>login-reverse-proxy</b>'," href='https://www.adminer.org/plugins/?version=".VERSION."'".target_blank());auth_error($m,$Mj,false);}}function
password_required(){static$I;if($I===null){$I=(bool)get_session("password_required");if(!$I){$mc=adminer()->credentials();$I=!is_object(Driver::connect($mc[0],$mc[1],""));if($I)set_session("password_required",true);}}return$I;}function
require_password_link($E){$Jh="<a href='https://www.adminer.org/password/'".target_blank().">".'More options'."</a>";if(!function_exists('password_hash'))return" $Jh";$Pj=($E!==null?$E:base64_encode(substr(hex2bin(rand_string()),0,12)));$ff=password_hash($Pj,PASSWORD_DEFAULT);$p="adminer-plugins.php";$Od=file_exists("adminer-plugins.php");if($Od)$Xf=($E!==null?sprintf('Add this line to %s to require the entered password:',"<b>$p</b>"):sprintf('Add this line to %s to require the password %s:',"<b>$p</b>","<b>$Pj</b>"));else{$p="<button name='password_less' value='".h($ff)."' class='link'>$p</button>";$Xf=($E!==null?sprintf('Save %s next to Adminer to require the entered password:',$p):sprintf('Save %s next to Adminer to require the password %s:',$p,"<b>$Pj</b>"));}$Pg="\t<a>new</a> Adminer\\Password(<span class='jush-apo'>'".h($ff)."'</span>),";$I="<p>$Xf
<pre><code class='jush'>".($Od?$Pg:"&lt;?php\n<a>return</a> <a>array</a>(\n$Pg\n);")."</code></pre>
<p>$Jh
";return" <a href='#password-less' class='toggle'>".'Require a password.'."</a>
<div id='password-less' class='hidden'>".($Od?$I:"<form method='post'>\n".$I.input_token()."</form>")."</div>";}if(preg_match('~^[-\w$./]+$~',$_POST["password_less"])&&verify_token()){header("Content-Type: application/octet-stream");header("Content-Disposition: attachment; filename=adminer-plugins.php");echo"<?php\nreturn array(\n\tnew Adminer\\Password('$_POST[password_less]'),\n);\n";exit;}$Ka=$_POST["auth"];if($Ka&&(!adminer()->verifyLoginToken()||verify_token())){session_regenerate_id();$zo=$Ka["driver"];$N=$Ka["server"];$V=$Ka["username"];$E=(string)$Ka["password"];$k=$Ka["db"];set_password($zo,$N,$V,$E);$_SESSION["db"][$zo][$N][$V][$k]=true;if($Ka["permanent"]){$x=implode("-",array_map('base64_encode',[$zo,$N,$V,$k]));$ik=adminer()->permanentLogin(true);$Mj[$x]="$x:".base64_encode($ik?encrypt_string($E,$ik):"");cookie("adminer_permanent",implode(" ",$Mj));}if(!array_diff(array_keys($_POST),["auth","token"])||$zo!=DRIVER||$N!=SERVER||$V!==$_GET["username"]||$k!=DB)redirect(auth_url($zo,$N,$V,$k));}elseif($_POST["logout"]&&(!$_SESSION["token"]||verify_token())){Driver::disconnect();foreach(["pwds","db","dbs","queries"]as$x)set_session($x,null);unset_permanent($Mj);redirect(substr(preg_replace('~\b(username|db|ns)=[^&]*&~','',ME),0,-1),'Logout successful.'.' '.sprintf('Thanks for using Adminer. Consider <a%s>donating</a>.'," href='https://www.adminer.org/donation/'".target_blank()));}elseif($Mj&&!$_SESSION["pwds"]){session_regenerate_id();$ik=adminer()->permanentLogin();foreach($Mj
as$x=>$X){list(,$_b)=explode(":",$X);list($zo,$N,$V,$k)=array_map('base64_decode',explode("-",$x));set_password($zo,$N,$V,decrypt_string(base64_decode($_b),$ik));$_SESSION["db"][$zo][$N][$V][$k]=true;}}function
unset_permanent(array&$Mj){foreach($Mj
as$x=>$X){list($zo,$N,$V,$k)=array_map('base64_decode',explode("-",$x));if($zo==DRIVER&&$N==SERVER&&$V==$_GET["username"]&&$k==DB)unset($Mj[$x]);}cookie("adminer_permanent",implode(" ",$Mj));}function
auth_error($m,array&$Mj,$ag=true){$Rl=session_name();if(isset($_GET["username"])){header("HTTP/1.1 403 Forbidden");if(($_COOKIE[$Rl]||$_GET[$Rl])&&!$_SESSION["token"])$m='Session expired. Please log in again.';elseif($ag&&($E=get_password())!==null){restart_session();add_invalid_login();if($E===false)$m
.=($m?'<br>':'').sprintf('Master password expired. <a href="https://www.adminer.org/en/extension/"%s>Implement</a> the %s method to make it permanent.',target_blank(),'<code>permanentLogin()</code>');set_password(DRIVER,SERVER,$_GET["username"],null);unset_permanent($Mj);}}if(!$_COOKIE[$Rl]&&$_GET[$Rl]&&ini_bool("session.use_only_cookies"))$m='Session support must be enabled.';$rj=session_get_cookie_params();cookie("adminer_key",($_COOKIE["adminer_key"]?:rand_string()),$rj["lifetime"]);if(!is_string($_SESSION["token"]))$_SESSION["token"]=rand_string();page_header('Login',$m,null);echo"<form method='post'>\n","<div>";if($_SERVER["HTTP_SEC_FETCH_SITE"]=="same-origin"&&hidden_fields($_POST,["auth","token"]))echo"<p class='message'>".'The action will be performed after successful login with the same credentials.'."\n";echo
input_token(),"</div>\n";adminer()->loginForm();echo"</form>\n";page_footer("auth");exit;}if(isset($_GET["username"])&&!class_exists('Adminer\Db')){unset($_SESSION["pwds"][DRIVER]);unset_permanent($Mj);page_header('No extension',sprintf('None of the supported PHP extensions (%s) are available.',implode(", ",Driver::$extensions)),false);page_footer("auth");exit;}$g='';if(isset($_GET["username"])&&is_string(get_password())){check_invalid_login($Mj);$mc=adminer()->credentials();$g=Driver::connect($mc[0],$mc[1],$mc[2]);if(is_object($g)){Db::$instance=$g;Driver::$instance=new
Driver($g);if($g->flavor)save_settings(["vendor-".DRIVER."-".SERVER=>get_driver(DRIVER)]);}}$Wg=null;if(!is_object($g)||($Wg=adminer()->login($_GET["username"],get_password()))!==true){$m=(is_string($g)?nl_br(h($g)):(is_string($Wg)?$Wg:'Invalid credentials.')).(preg_match('~^ | $~',get_password())?'<br>'.'There is a space in the entered password, which might be the cause.':'');auth_error($m,$Mj);}if($_POST["logout"]&&$_SESSION["token"]&&!verify_token()){page_header('Logout','Invalid CSRF token. Submit the form again.');page_footer("db");exit;}if(!is_string($_SESSION["token"]))$_SESSION["token"]=rand_string();stop_session(true);$m='';if($_POST){if(!verify_token()){header("HTTP/1.1 403 Forbidden");$m='Invalid CSRF token. Submit the form again.'.' '.'If you did not send this request from Adminer, close this page.';}}elseif($_SERVER["REQUEST_METHOD"]=="POST"){header("HTTP/1.1 413 Content Too Large");$m=sprintf('The POST data is too large. Reduce the data or increase the %s configuration directive.',"<b>post_max_size</b>");if(isset($_GET["sql"]))$m
.=' '.'You can upload a large SQL file via FTP and import it from the server.';}function
print_select_result($H,$h=null,array$Yi=[],&$z=0,&$ld=false){$Rg=[];$w=[];$e=[];$T=[];$fk=[];$pd=[];$Qn=[];$I=[];$Gh=$ld;$ld=false;for($s=0;(!$z||$s<$z)&&is_array($J=$H->fetch_row());$s++){if(!$s){echo"<div class='scrollable'>\n","<table class='nowrap odds'".($Gh?on('click','tableClick').on('dblclick','tableClick').on('keydown','editingKeydown'):"").">\n","<thead><tr>";for($lg=0;$lg<count($J);$lg++){$n=$H->fetch_field();$B=$n->name;$R=(isset($n->table)?$n->table:"");$Xi=(isset($n->orgtable)?$n->orgtable:"");$Wi=(isset($n->orgname)?$n->orgname:$B);$Pn=driver()->typeName($n);if($Yi&&JUSH=="sql")$Rg[$lg]=($B=="table"?"table=":($B=="possible_keys"?"indexes=":null));elseif($Xi!=""){$ua=($R!=""?$R:$Xi);if($R!="")$I[$R]=$Xi;if(!isset($w[$ua])){if(!isset($fk[$Xi])){$fk[$Xi]=[];foreach(indexes($Xi,$h)as$v){if($v["type"]=="PRIMARY"){$fk[$Xi]=array_flip($v["columns"]);break;}}}$T[$ua]=$Xi;$w[$ua]=$fk[$Xi];$e[$ua]=$fk[$Xi];}if(isset($e[$ua][$Wi])){unset($e[$ua][$Wi]);$w[$ua][$Wi]=$lg;$Rg[$lg]=$ua;}elseif($Gh&&isset($n->orgname)&&$n->db==DB&&!is_blob(["type"=>$Pn]))$pd[$lg]=[$ua,$Wi,preg_match('~text|json|lob~',$Pn)];}$Qn[$lg]=$Pn;echo"<th title='".h(trim(($Xi!=""?"$Xi.$Wi":($n->name!=$Wi?$Wi:""))." ".$Pn))."'>".h($B).($Yi?doc_link(['sql'=>"explain-output.html#explain_".strtolower($B),'mariadb'=>"explain/#the-columns-in-explain-select",]):"");}foreach($pd
as$lg=>$lb){if($e[$lb[0]])unset($pd[$lg]);}echo"<tbody>\n";}$zf=[];foreach($w
as$ua=>$v){if($v&&!$e[$ua]){$u="";foreach($v
as$Fb=>$lg){if($J[$lg]===null){$u=null;break;}$u
.="&where[".url_escape(bracket_escape($Fb))."]=".url_escape($J[$lg]);}$zf[$ua]=$u;}}echo"<tr>";foreach($J
as$x=>$X){$_="";if(isset($Rg[$x])){if($Yi&&JUSH=="sql"){$R=$J[array_search("table=",$Rg)];$_=ME.$Rg[$x].url_escape($Yi[$R]!=""?$Yi[$R]:$R);}elseif(idx($zf,$Rg[$x])!==null)$_=ME."edit=".url_escape($T[$Rg[$x]]).$zf[$Rg[$x]];}$tf=select_value($X,$_,['type'=>(preg_match('~binary~',$Qn[$x])?'blob':$Qn[$x])],null);$c="";$lb=idx($pd,$x);if($lb&&idx($zf,$lb[0])!==null&&is_utf8($X)){$ld=true;$c=" data-name='".h("val[".bracket_escape($T[$lb[0]])."][".bracket_escape(substr($zf[$lb[0]],1))."][".bracket_escape($lb[1])."]")."' data-text='".($lb[2]?1:0)."'".(html_entity_decode(strip_tags($tf),ENT_QUOTES,"UTF-8")!==$X?" data-value='".h($X)."'":"");}echo"<td".(preg_match(number_type(),$Qn[$x])?" class='number'":"")."$c>$tf";}}$z=$s;echo($s?"</table>\n</div>":"<p class='message'>".'No rows.')."\n";return$I;}function
textarea($B,$Y,$K=10,$Jb=80,$og=JUSH,$Cd=0,$Ag=""){echo"<textarea name='".h($B)."' rows='$K' cols='$Jb' class='sqlarea jush-".h($og)."' spellcheck='false' wrap='off'".($Cd?" data-error-line='$Cd'":"").($Ag?" aria-labelledby='$Ag'":"").">\n";if(is_array($Y)){foreach($Y
as$X)echo
h($X[0])."\n\n\n";}else
echo
h($Y);echo"</textarea>";}function
select_input($c,array$Ri,$Y="",$Nj=""){if($Ri&&$Y!=""&&!isset($Ri[$Y]))$Ri=[$Y=>$Y]+$Ri;$bn=($Ri?"select":"input");return"<$bn$c".($Ri?"><option value=''>$Nj".optionlist($Ri,$Y,true)."</select>":" size='10' value='".h($Y)."' placeholder='$Nj'>");}function
json_row($x,$X=null,$Gd=true){static$me=true;if($me)echo"{";if($x!=""){echo($me?"":",")."\n\t\"".addcslashes($x,"\r\n\t\"\\/").'": '.($X!==null?($Gd?'"'.addcslashes($X,"\r\n\"\\/").'"':$X):'null');$me=false;}else{echo"\n}\n";$me=true;}}function
flat_collations(){$Ib=collations();return(is_array(reset($Ib))?call_user_func_array('array_merge',array_values($Ib)):$Ib);}function
edit_type($x,array$n,array$Ib,array$we=[],array$Wd=[]){$U=(string)$n["type"];echo"<td><select name='".h($x)."[type]' class='type' aria-labelledby='label-type'".on_help_value().">";if($U&&!array_key_exists($U,driver()->types())&&!isset($we[$U])&&!in_array($U,$Wd))$Wd[]=$U;$zm=driver()->structuredTypes();if($we)$zm['Foreign keys']=$we;echo
optionlist(array_merge($Wd,$zm),$U),"</select><td>","<input name='".h($x)."[length]' value='".h($n["length"])."' size='3'".(!$n["length"]&&preg_match('~var(char|binary)$~',$U)?" class='required'":"")." aria-labelledby='label-length'>","<td class='options'>",($Ib?"<input list='collations' name='".h($x)."[collation]'".option_types($U,'('.text_type().')$')." value='".h($n["collation"])."' placeholder='(".'collation'.")'>":''),(driver()->unsigned?"<select name='".h($x)."[unsigned]'".option_types($U,'^$|'.number_type()).'><option>'.optionlist(driver()->unsigned,$n["unsigned"]).'</select>':''),(isset($n['on_update'])?"<select name='".h($x)."[on_update]'".option_types($U,'timestamp|datetime').'>'.optionlist([""=>"(".'ON UPDATE'.")","CURRENT_TIMESTAMP"],(preg_match('~^CURRENT_TIMESTAMP~i',$n["on_update"])?"CURRENT_TIMESTAMP":$n["on_update"])).'</select>':''),($we?"<select name='".h($x)."[on_delete]'".option_types($U,'`')."><option value=''>(".'ON DELETE'.")".optionlist(explode("|",driver()->onActions),$n["on_delete"])."</select>":"");}function
option_types($U,$Qn){return" data-types='".h($Qn)."'".(preg_match("~$Qn~",$U)?"":" class='hidden'");}function
process_length($y){if(JUSH=="mssql"&&preg_match('~^\s*\(?\s*max\s*\)?\s*$~i',$y))return"(max)";if(JUSH=="oracle"&&preg_match('~^\s*\(?\s*(\d+)\s+(CHAR|BYTE)\s*\)?\s*$~i',$y,$A))return"($A[1] ".strtoupper($A[2]).")";if(JUSH=="oracle"&&preg_match('~^\s*\(?\s*\*\s*,\s*(-?\d+)\s*\)?\s*$~',$y,$A))return"(*,$A[1])";$_d=driver()->enumLength;return(preg_match("~^\\s*\\(?\\s*$_d(?:\\s*,\\s*$_d)*+\\s*\\)?\\s*\$~",$y)&&preg_match_all("~$_d~",$y,$bh)?"(".implode(",",$bh[0]).")":preg_replace('~^[0-9].*~','(\0)',preg_replace('~[^-0-9,+()[\]]~','',$y)));}function
process_in($X){$X=preg_replace('~^\s*\(\s*(.*?)\s*\)\s*$~s','\1',$X);$yk="'(?:[^']|'')*+'";$kg=(preg_match("~^\\s*$yk(?:\\s*,\\s*$yk)*+\\s*\$~",$X)&&preg_match_all("~$yk~",$X,$bh)?array_map('Adminer\idf_unescape',$bh[0]):array_map('trim',explode(",",$X)));return"(".implode(", ",array_map('Adminer\q',$kg)).")";}function
process_between($X){$yk="('(?:[^']|'')*+')";$_k=(preg_match("~^\\s*$yk\\s+AND\\s+$yk\\s*\$~i",$X,$A)?[idf_unescape($A[1]),idf_unescape($A[2])]:preg_split('~\s+AND\s+~i',trim($X)));return(count($_k)==2?q($_k[0])." AND ".q($_k[1]):"NULL AND NULL");}function
process_type(array$n,$Gb="COLLATE"){return" ".(is_user_type($n["type"])?idf_escape($n["type"]):$n["type"]).process_length($n["length"]).(preg_match(number_type(),$n["type"])&&in_array($n["unsigned"],driver()->unsigned)?" $n[unsigned]":"").(preg_match('~'.text_type().'~',$n["type"])&&$n["collation"]?" $Gb ".(JUSH=="mssql"&&preg_match('~^\w+$~',$n["collation"])?$n["collation"]:q($n["collation"])):"");}function
process_field(array$n,array$Mn){return[idf_escape(trim($n["field"])),process_type($Mn),($n["null"]?" NULL":" NOT NULL"),default_value($n),(preg_match('~timestamp|datetime~',$n["type"])&&$n["on_update"]?" ON UPDATE $n[on_update]".process_length($n["length"]):(preg_match('~'.geometry_type().'~',$n["type"])&&$n["srid"]!=""?" SRID ".number($n["srid"]):"")),(support("comment")&&$n["comment"]!=""?" COMMENT ".q($n["comment"]):""),($n["auto_increment"]?auto_increment():null),];}function
default_value(array$n){if($n["default"]===null)return"";$l=str_replace("\r","",$n["default"]);$Je=$n["generated"];$Q=!preg_match('~]$~',$n["length"])&&(preg_match('~char|binary|text|clob|json|enum|set|String~',$n["type"])||driver()->enumLength($n));$sj=(JUSH=="sqlite"||(JUSH=="sql"&&$n["default_sql"]&&!preg_match("~^(current_timestamp(\\(\\d*\\))?|[bx]'[\\da-f]*')$~i",$l)));return(in_array($Je,driver()->generated)?(JUSH=="mssql"?" AS ($l)".($Je=="VIRTUAL"?"":" $Je"):" GENERATED ALWAYS AS ($l) $Je"):(preg_match('~^GENERATED ~i',$l)?" $l":" DEFAULT ".(!$n["default_sql"]&&($Q||preg_match('~^(?![a-z])~i',$l))?(JUSH=="sql"&&preg_match('~text|json~',$n["type"])?"(".q($l).")":q($l)):($sj?"($l)":$l))));}function
edit_fields(array$o,array$Ib,$U="TABLE",array$we=[]){$o=array_values($o);$Cc=(($_POST?$_POST["defaults"]:get_setting("defaults"))?"":" class='hidden'");$Ob=(($_POST?$_POST["comments"]:get_setting("comments"))?"":" class='hidden'");echo"<thead><tr>\n",($U=="PROCEDURE"?"<td>":""),"<th id='label-name'>".($U=="TABLE"?'Column name':'Parameter name'),"<th id='label-type'>".'Type'."<textarea id='enum-edit' rows='4' cols='12' wrap='off' hidden></textarea>".script("qs('#enum-edit').onblur = editingLengthBlur;"),"<th id='label-length'>".'Length',"<th>".'Options';if($U!="TABLE"&&support("routine_default"))echo"<th id='label-default'>".'Default value';if($U=="TABLE")echo"<th id='label-null'>NULL\n","<th><input type='radio' name='auto_increment_col' value=''><abbr id='label-ai' title='".'Auto Increment'."'>A_I</abbr>",doc_link(['sql'=>"example-auto-increment.html",'mariadb'=>"auto_increment/",'sqlite'=>"autoinc.html",'pgsql'=>"datatype-numeric.html#DATATYPE-SERIAL",'cockroach'=>"serial",'mssql'=>"t-sql/statements/create-table-transact-sql-identity-property",]),"<th id='label-default'$Cc>".'Default value',(support("comment")?"<th id='label-comment'$Ob>".'Comment':"");$Eg=!support("move_col");echo"<td>".icon("plus","add[".($Eg?count($o):0)."]","+",'Add next',($Eg?on('click','editingAddLastRow'):"")),"<tbody".on('click','editingClick').on('input','editingInput').on('keydown','editingKeydown').">\n";foreach($o
as$s=>$n){$s++;$Zi=$n[($_POST?"orig":"field")];$Rc=(isset($_POST["add"][$s-1])||(isset($n["field"])&&!idx($_POST["drop_col"],$s)))&&(support("drop_col")||$Zi=="");echo"<tr".($Rc?"":" hidden").">\n",($U=="PROCEDURE"?"<td>".html_select("fields[$s][inout]",explode("|",driver()->inout),$n["inout"]):"")."<th>",(support("move_col")?icon("move","","↕",'Move')." ":"");if($Rc)echo"<input name='fields[$s][field]' value='".h($n["field"])."' data-maxlength='64' autocapitalize='off' aria-labelledby='label-name'".(isset($_POST["add"][$s-1])?" autofocus":"").">";echo
input_hidden("fields[$s][orig]",$Zi);edit_type("fields[$s]",$n,$Ib,$we);if($U!="TABLE"&&support("routine_default"))echo"<td><input name='fields[$s][default]' value='".h($n["default"])."' aria-labelledby='label-default'>";if($U=="TABLE"){echo(JUSH=="sql"&&min_version(8,99)?"<input type='number' name='fields[$s][srid]'".option_types((string)$n["type"],geometry_type())." value='".h($n["srid"])."' min='0' placeholder='(SRID)' title='SRID'>":""),"<td><label class='block'>".checkbox("fields[$s][null]",1,$n["null"],"","","","label-null")."</label>","<td><label class='block'><input type='radio' name='auto_increment_col' value='$s'".($n["auto_increment"]?" checked":"")." aria-labelledby='label-ai'></label>","<td$Cc>".html_select("fields[$s][generated]",array_merge(["","DEFAULT","DEFAULT SQL"],driver()->generated),$n["generated"],"","label-default")." ";$c=" name='fields[$s][default]' aria-labelledby='label-default'";$Y=h($n["default"]);echo(preg_match('~\n~',$n["default"])?"<textarea$c rows='2' cols='30' style='vertical-align: bottom;'>\n$Y</textarea>":"<input$c value='$Y'>");if(support("comment")){$c=" name='fields[$s][comment]' data-maxlength='".(min_version(5.5)?1024:255)."' aria-labelledby='label-comment'";echo"<td$Ob>".adminer()->commentInput('COLUMN',$c,$n["comment"]);}}echo"<td>",(support("move_col")?icon("plus","add[$s]","+",'Add next')." ":""),($Zi==""||support("drop_col")?icon("cross","drop_col[$s]","x",'Remove'):"");}}function
process_fields(array&$o){if($_POST["add"]){$o=array_values($o);array_splice($o,key($_POST["add"]),0,[[]]);}return$_POST["add"]||$_POST["drop_col"];}function
drop_create($ed,$i,$gd,$hn,$id,$Vg,$wh,$uh,$vh,$Bi,$bi){if($_POST["drop"])query_redirect($ed,$Vg,$wh);elseif($Bi=="")query_redirect($i,$Vg,$vh);elseif(support("transaction_ddl")){driver()->begin();queries_redirect($Vg,$uh,queries($ed)&&queries($i)&&driver()->commit());driver()->rollback();}elseif($Bi!=$bi){$lc=queries($i);queries_redirect($Vg,$uh,$lc&&queries($ed));if($lc&&$gd)queries($gd);}else
queries_redirect($Vg,$uh,queries($hn)&&queries($id)&&queries($ed)&&queries($i));}function
create_trigger($Fi,array$J){$on=" $J[Timing] $J[Event]".(preg_match('~ OF~',$J["Event"])?" $J[Of]":"");return"CREATE TRIGGER ".idf_escape($J["Trigger"]).(JUSH=="mssql"?$Fi.$on:$on.$Fi).preg_replace('~[\s;]+$~',''," $J[Type]\n$J[Statement]").";";}function
q_dollar($Q){$Ic='$$';while(strpos($Q.$Ic,$Ic)!=strlen($Q))$Ic='$_'.substr($Ic,1);return$Ic.$Q.$Ic;}function
routine_collate($Hb){static$rb=[];if($Hb&&!$rb){foreach(collations()as$qb=>$wo){foreach((array)$wo
as$X)$rb[$X]=$qb;}}return($rb[$Hb]?"CHARACTER SET ".q($rb[$Hb])." ":"")."COLLATE";}function
create_routine($al,array$J){$O=[];$o=$J["fields"];ksort($o);foreach($o
as$n){if($n["field"]!=""){$Sf=(preg_match("~^(".driver()->inout.")\$~",$n["inout"])?$n["inout"]:"");$l=(support("routine_default")&&$n["default"]!=""?(JUSH=="mssql"?" = ":" DEFAULT ").$n["default"]:"");$O[]="\n  ".(JUSH=="mssql"?"@$n[field]".process_type($n).$l.($Sf?" $Sf":""):($Sf?"$Sf ":"").idf_escape($n["field"]).process_type($n,routine_collate($n["collation"])).$l);}}$Fc="";$Ri=[];foreach(routine_options($al)as$x=>$xo){$Y=idx($J["options"],$x,"");if($x=="DEFINER")$Fc=($Y?" $x=".implode("@",array_map('Adminer\q',explode("@",$Y,2))):"");elseif(!$xo){if($Y!="")$Ri[]="$x ".q($Y);}elseif($Y!=reset($xo)&&in_array($Y,$xo))$Ri[]=$Y;}$Cg=$J["language"];$Gc=preg_replace('~[\s;]+$~','',$J["definition"]);$ad=(JUSH=="pgsql"||($Cg&&$Cg!="sql"));$qj=($O?implode(",",$O)."\n":"");return"CREATE$Fc $al ".table(trim($J["name"])).(JUSH=="mssql"&&$al=="PROCEDURE"?rtrim($qj):" ($qj)").($al=="FUNCTION"?"\nRETURNS".process_type($J["returns"],routine_collate($J["returns"]["collation"])):"").($Cg?" LANGUAGE $Cg":"").($Ri?"\n".implode(" ",$Ri):"").($ad?" AS ".q_dollar("\n".trim($Gc)."\n"):(JUSH=="mssql"?"\nAS":"")."\n$Gc;");}function
remove_definer($G){$Fc=implode("@",array_map('Adminer\idf_escape',explode("@",logged_user(),2)));return
preg_replace('(^([A-Z =]+) DEFINER='.preg_quote($Fc).')','\1',$G);}function
object_name($U,$R,array$e){return
str_replace(["{table}","{columns}"],[$R,implode("_",$e)],adminer()->namePattern($U));}function
format_foreign_key(array$q,$B=""){$k=$q["db"];$li=$q["ns"];return($B!=""?" CONSTRAINT ".idf_escape($B):"")." FOREIGN KEY (".implode(", ",array_map('Adminer\idf_escape',$q["source"])).") REFERENCES ".($k!=""&&$k!=$_GET["db"]?idf_escape($k).".":"").($li!=""&&$li!=$_GET["ns"]?idf_escape($li).".":"").idf_escape($q["table"])." (".implode(", ",array_map('Adminer\idf_escape',$q["target"])).")".(preg_match("~^(".driver()->onActions.")\$~",$q["on_delete"])?" ON DELETE $q[on_delete]":"").(preg_match("~^(".driver()->onActions.")\$~",$q["on_update"])?" ON UPDATE $q[on_update]":"").($q["deferrable"]?" $q[deferrable]":"");}function
tar_file($p,$tn){$I=pack("a100a8a8a8a12a12",$p,644,0,0,decoct($tn->size),decoct(time()));$xb=8*32;for($s=0;$s<strlen($I);$s++)$xb+=ord($I[$s]);$I
.=sprintf("%06o\0 ",$xb);echo$I,str_repeat("\0",512-strlen($I));$tn->send();echo
str_repeat("\0",511-($tn->size+511)%512);}function
doc_version(){$Ol=connection()->server_info;if(JUSH=='oracle'){preg_match('~(?:.* |^)(\d+)\.\d+\.\d+\.\d+\.\d+~s',$Ol,$A);return($A[1]>=18?$A[1]:"19");}$Ik=(JUSH=='sql'||connection()->flavor=='cockroach'?'~^\d+\.\d+~':'~^\d\.?\d~');$_o=(preg_match($Ik,$Ol,$A)?$A[0]:"");if(JUSH=='mssql')return($_o>=15?"sql-server-ver$_o":($_o==12?"azuresqldb-current":"sql-server-2017"));return$_o;}function
doc_link(array$Ij,$in="📖"){$_o=doc_version();$io=['sql'=>"https://dev.mysql.com/doc/refman/$_o/en/",'sqlite'=>"https://www.sqlite.org/",'pgsql'=>"https://www.postgresql.org/docs/".(connection()->flavor=='cockroach'?"current":$_o)."/",'mssql'=>"https://learn.microsoft.com/en-us/sql/",'oracle'=>"https://docs.oracle.com/en/database/oracle/oracle-database/$_o/",];if(connection()->flavor=='maria'){$io['sql']="https://mariadb.com/kb/en/";$Ij['sql']=($Ij['mariadb']?:str_replace(".html","/",$Ij['sql']));}if(connection()->flavor=='cockroach'&&$Ij['cockroach']){$io['pgsql']="https://docs.cockroachlabs.com/docs/v$_o/";$Ij['pgsql']=$Ij['cockroach'];}return($Ij[JUSH]?" <a href='".h($io[JUSH].$Ij[JUSH].(JUSH=='mssql'?"?view=$_o":""))."'".target_blank()." class='doc' title='".'Documentation'."'>$in</a>":"");}function
db_size($k){if(!connection()->select_db($k))return"?";$I=0;foreach(table_status()as$S)$I+=$S["Data_length"]+$S["Index_length"];return
adminer()->formatSizeValue($I);}function
set_utf8mb4($i){static$O=false;if(!$O&&preg_match('~\butf8mb4~i',$i)){$O=true;echo"SET NAMES ".charset(connection()).";\n\n";}}if(DB==""&&isset($_GET["ns"]))redirect(remove_from_uri('ns'),null,301);if(!(DB!=""?connection()->select_db(DB):isset($_GET["sql"])||isset($_GET["dump"])||isset($_GET["database"])||isset($_GET["processlist"])||isset($_GET["privileges"])||isset($_GET["user"])||isset($_GET["variables"])||$_GET["script"]=="connect")){if(DB!=""||$_GET["refresh"]){restart_session();set_session("dbs",null);}if(DB!="")page_header('Database'.": ".h(DB),adminer()->error(),true,"","db");else{if(!isset($_GET["db"])&&support("single_db")){$j=adminer()->databases();if($j)redirect(ME."db=".url_escape($j[0]));}if($_POST["db"]&&!$m)queries_redirect(substr(ME,0,-1),'Databases have been dropped.',drop_databases($_POST["db"]));page_header('Select database',$m,false);echo"<p class='links'>\n";foreach(['database'=>'Create database','privileges'=>'Privileges','processlist'=>'Process list','variables'=>'Variables','status'=>'Status',]as$x=>$X){if(support($x))echo"<a href='".h(ME)."$x='>$X</a>\n";}echo"<p>".sprintf('%s version: %s through PHP extension %s',get_driver(DRIVER),"<b>".h(connection()->server_info)."</b>","<b>".connection()->extension."</b>")."\n","<p>".sprintf('Logged in as: %s',"<b>".h(logged_user())."</b>")."\n";$j=adminer()->databases();$ke=$_GET["filter"];if($ke!=""){foreach($j
as$x=>$k){if(stripos($k,$ke)===false)unset($j[$x]);}}if($j){$nl=support("scheme");echo"<form method='post'>\n","<table class='checkable odds'".on('click','tableClick').on('dblclick','tableClick').">\n","<thead><tr>".(support("database")?"<td class='hover'>":"")."<th".(JUSH!='mssql'?" aria-sort='ascending'":"").">".'Database'.(get_session("dbs")!==null?" - <a href='".h(ME)."refresh=1'>".'Refresh'."</a>":"")."<th>".'Collation'."<th>".'Tables'."<th>".'Size'." - <a href='".h(ME)."dbsize=1'".on('click','ajaxSetHtml',ME."script=connect").">".'Compute'."</a>"."<tbody>\n";$j=($_GET["dbsize"]?count_tables($j):array_flip($j));$s=0;foreach($j
as$k=>$T){$Zk=h(preg_replace('~&db=[^&]*~','',ME))."db=".url_escape($k);$t="db-".($s++);echo"<tr>".(support("database")?"<td class='hover'>".checkbox("db[]",$k,in_array($k,(array)$_POST["db"]),"","","",$t):""),"<th><a href='$Zk' id='$t'>".h($k)."</a>";$Hb=h(db_collation($k,[]));echo"<td>".(support("database")?"<a href='$Zk".($nl?"&amp;ns=":"")."&amp;database=' title='".'Alter database'."'>$Hb</a>":$Hb),"<td align='right'><a href='$Zk&amp;schema=' id='tables-".h($k)."' title='".'Database schema'."'>".($_GET["dbsize"]?format_number($T):"?")."</a>","<td align='right' id='size-".h($k)."'>".($_GET["dbsize"]?db_size($k):"?"),"\n";}echo"</table>\n",(support("database")?"<div class='footer'><div>\n"."<fieldset><legend>".'Selected'." <span id='selected'></span></legend><div>\n"."<input type='hidden' name='all' value=''".on('click','countDbs').">\n"."<input type='submit' name='drop' value='".'Drop'."'".confirm().">\n"."</div></fieldset>\n"."</div></div>\n":""),input_token(),"</form>\n",script("tableCheck();");}$oa=adminer();$Rj=($oa
instanceof
Plugins?$oa->plugins:[]);$dd=($oa
instanceof
Plugins?$oa->drivers:[]);$Oc=design_checksums();if($Rj||$dd||$Oc){$yb=($oa
instanceof
Plugins?$oa->checksums():[]);$ui=Plugins::officialChecksums();$do=function($ho){return" (<a href='$ho'".target_blank()." class='update'>".VERSION."</a>)";};$Qj=function($ge)use($yb,$ui,$do){return($yb[$ge]&&$ui[$ge]&&$yb[$ge]!==$ui[$ge]?$do("https://www.adminer.org/plugins/?version=".VERSION):"");};echo"<div class='plugins'>\n","<h3>".'Loaded plugins'."</h3>\n<ul>\n";foreach($Rj
as$Oj){$Gk=new
\ReflectionObject($Oj);$Lc=Plugins::describe($Oj);echo"<li><b>".h(Plugins::pluginName($Oj))."</b>".($Lc!=""?": $Lc":"").$Qj(basename((string)$Gk->getFileName(),'.php'))."\n";}foreach($dd
as$t=>$B)echo"<li><b>".h($t)."</b>: ".h($B).$Qj(basename((string)$oa->driverFiles[$t],'.php'))."\n";if($Oc){$wi=official_design_checksums();foreach($Oc
as$p=>$Nc){list($B,$xb)=$Nc;$vi=$wi["$B/$p"];echo"<li><b>".h($p)."</b>".h($B?": $B":"").($vi&&$vi!==$xb?$do("https://www.adminer.org/?version=".VERSION."#extras"):"")."\n";}}echo"</ul>\n";adminer()->pluginsLinks();echo"</div>\n";}}page_footer("db");exit;}if(support("scheme")){if(DB!=""&&$_GET["ns"]!==""){if(!isset($_GET["ns"]))redirect(preg_replace('~&db=[^&]+~','\0&ns='.url_escape(get_schema()),relative_uri()));if(!set_schema($_GET["ns"]))page_header('Schema'.h(": $_GET[ns]"),adminer()->error(),true,"","ns");}}adminer()->afterConnect();class
TmpFile{private$handler;var$size=0;function
__construct(){$this->handler=tmpfile();}function
write($cc){$this->size+=strlen($cc);fwrite($this->handler,$cc);}function
send(){fseek($this->handler,0);fpassthru($this->handler);fclose($this->handler);}}if($_GET["select"]!=""&&($_POST["edit"]||$_POST["clone"])&&!$_POST["save"])$_GET["edit"]=$_GET["select"];if(isset($_GET["callf"]))$_GET["call"]=$_GET["callf"];if(isset($_GET["function"]))$_GET["procedure"]=$_GET["function"];if(isset($_GET["download"])){$a=$_GET["download"];$o=fields($a);header("Content-Type: application/octet-stream");$xo=array_merge((array)$_GET["where"],(array)$_GET["val"]);header("Content-Disposition: attachment; filename=".friendly_url("$a-".implode("_",$xo)).".".friendly_url($_GET["field"]));$M=[idf_escape($_GET["field"])];$H=driver()->select($a,$M,[where($_GET,$o)],$M);$J=($H?$H->fetch_row():[]);echo
driver()->value($J[0],$o[$_GET["field"]]);exit;}elseif(isset($_GET["table"])){$a=$_GET["table"];$o=fields($a);if(!$o)$m=adminer()->error();$S=table_status1($a);$B=adminer()->tableName($S);$m=$m?:h($S["Error"]);page_header(($o&&is_view($S)?$S['Engine']=='materialized view'?'Materialized view':'View':'Table').": ".($B!=""?$B:h($a)),$m,[],"",(!$o&&driver()->primary==""),($o?doc_link([JUSH=>driver()->tableHelp($a,is_view($S))]):""));$Yk=[];foreach($o
as$x=>$n)$Yk+=$n["privileges"];adminer()->selectLinks($S,(isset($Yk["insert"])||!support("table")?"":null));$f=$S["Comment"];if($f!="")echo"<p class='nowrap'>".'Comment'.": ".adminer()->commentValue('TABLE',$f)."\n";if($o)adminer()->tableStructurePrint($o,$S);function
tables_links(array$T){echo"<ul>\n";foreach($T
as$J){$_=preg_replace('~&ns=[^&]*~',"&ns=".url_escape($J["ns"]),ME);echo"<li><a href='".h($_."table=".url_escape($J["table"]))."'>".($J["ns"]!=$_GET["ns"]?"<b>".h($J["ns"])."</b>.":"").h($J["table"])."</a>";}echo"</ul>\n";}$Qf=driver()->inheritsFrom($a);if($Qf){echo"<h3>".'Inherits from'."</h3>\n";tables_links($Qf);}if(support("indexes")&&driver()->supportsIndex($S)){echo"<div>\n","<h3 id='indexes'>".'Indexes'."</h3>\n";$w=indexes($a);if($w)adminer()->tableIndexesPrint($w,$S);if(driver()->supportsAlterIndex($S))echo'<p class="links hover"><a href="'.h(ME).'indexes='.url_escape($a).'">'.'Alter indexes'."</a>\n";echo"</div>\n";}if(!is_view($S)&&driver()->supportsAlterTable($S)){if(fk_support($S)){echo"<div>\n","<h3 id='foreign-keys'>".'Foreign keys'."</h3>\n";$we=foreign_keys($a);$za=function_exists('Adminer\alter_table');if($we){echo"<table>\n","<thead><tr><th>".'Source'."<th>".'Target'."<th>".'ON DELETE'."<th>".'ON UPDATE'.($za?"<td class='hover'>":"")."<tbody>\n";$s=0;foreach($we
as$B=>$q){$t="fk-".($s++);echo"<tr".(!is_int($B)?" title='".h($B)."'":"").">","<th id='$t'><i>".implode("</i>, <i>",array_map('Adminer\h',$q["source"]))."</i>";$_=($q["db"]!=""?preg_replace('~&db=[^&]*~',"&db=".url_escape($q["db"]),ME):($q["ns"]!=""?preg_replace('~&ns=[^&]*~',"&ns=".url_escape($q["ns"]),ME):ME));echo"<td><a href='".h($_."table=".url_escape($q["table"]))."'>".($q["db"]!=""&&$q["db"]!=DB?"<b>".h($q["db"])."</b>.":"").($q["ns"]!=""&&$q["ns"]!=$_GET["ns"]?"<b>".h($q["ns"])."</b>.":"").h($q["table"])."</a>","(<i>".implode("</i>, <i>",array_map('Adminer\h',$q["target"]))."</i>)","<td>".h($q["on_delete"]),"<td>".h($q["on_update"]),($za?'<td class="hover"><a href="'.h(ME.'foreign='.url_escape($a).'&name='.url_escape($B)).'"'." id='$t-alter' aria-labelledby='$t-alter $t'>".'Alter'.'</a>':''),"\n";}echo"</table>\n";}echo($za?'<p class="links hover"><a href="'.h(ME).'foreign='.url_escape($a).'">'.'Create foreign key'."</a>\n":''),"</div>\n";}if(support("check")){echo"<div>\n","<h3 id='checks'>".'Checks'."</h3>\n";$tb=driver()->checkConstraints($a);if($tb){echo"<table>\n";$s=0;foreach($tb
as$x=>$X){$t="check-".($s++);echo"<tr".($x!=$X?" title='".h($x)."'":"").">","<td id='$t'><code class='sql jush-".JUSH."'>".shorten_utf8(preg_replace('~\s+~',' ',ltrim($X)),80,"</code>"),"<td class='hover'><a href='".h(ME.'check='.url_escape($a).'&name='.url_escape($x))."' id='$t-alter' aria-labelledby='$t-alter $t'>".'Alter'."</a>","\n";}echo"</table>\n";}echo'<p class="links hover"><a href="'.h(ME).'check='.url_escape($a).'">'.'Create check'."</a>\n","</div>\n";}}if(support(is_view($S)?"view_trigger":"trigger")&&driver()->supportsAlterTable($S)){echo"<div>\n","<h3 id='triggers'>".'Triggers'."</h3>\n";$Jn=triggers($a);if($Jn){echo"<table>\n";$s=0;foreach($Jn
as$x=>$X){$t="trigger-".($s++);echo"<tr valign='top'><td>".h($X[0])."<td>".h($X[1])."<th id='$t'>".h($x)."<td class='hover'><a href='".h(ME.'trigger='.url_escape($a).'&name='.url_escape($x))."' id='$t-alter' aria-labelledby='$t-alter $t'>".'Alter'."</a>";$al=$X[2];if($al){$cl=preg_replace('~&ns=[^&]*~',"&ns=".url_escape($al["ns"]),ME).'function='.url_escape($al["function"]).'&name='.url_escape($al["name"]);echo", <a href='".h($cl)."' title='".h($al["name"])."' id='$t-function' aria-labelledby='$t-function $t'>".'Alter function'."</a>";}echo"\n";}echo"</table>\n";}echo'<p class="links hover"><a href="'.h(ME).'trigger='.url_escape($a).'">'.'Create trigger'."</a>\n","</div>\n";}$Ul=driver()->shadowTables($a);if($Ul){echo"<h3 id='shadow-tables'>".'Shadow tables'."</h3>\n";tables_links($Ul);}$Pf=driver()->inheritedTables($a);if($Pf){echo"<h3 id='partitions'>".'Inherited by'."</h3>\n";$wj=driver()->partitionsInfo($a);if($wj)echo"<p><code class='sql jush-".JUSH."'>BY ".h("$wj[partition_by]($wj[partition])")."</code>\n";tables_links($Pf);}}elseif(isset($_GET["schema"])){page_header('Database schema',"",[],h(DB.($_GET["ns"]?".$_GET[ns]":"")));function
schema_column($R,array$Fk,array&$e){if(!isset($e[$R])){$e[$R]=0;foreach((array)idx($Fk,$R)as$B=>$Hk){if($B!=$R)$e[$R]=max($e[$R],schema_column($B,$Fk,$e)+1);}}return$e[$R];}function
type_class($U){foreach(['char'=>'text','date'=>'time|year','binary'=>'blob','enum'=>'set',]as$x=>$X){if(preg_match("~$x|$X~",$U))return" class='$x'";}}$Sm=[];$Um=[];$Tm=[];$de=[];$ca=($_GET["schema"]?:$_COOKIE["adminer_schema-".str_replace(".","_",DB)]);preg_match_all('~([^:]+):([-0-9.]+)x([-0-9.]+)(_|$)~',$ca,$bh,PREG_SET_ORDER);foreach($bh
as$s=>$A){$Sm[$A[1]]=[(float)$A[2],(float)$A[3]];$Um[]="\n\t'".js_escape($A[1])."': [ $A[2], $A[3] ]";}$L=[];$Fk=[];$we=[];$xa=driver()->allFields();$lf=[];$Vm=[];foreach(table_status('',true)as$R=>$S){if(!is_view($S)){if(adminer()->tableName($S)!=""&&!$S["dependent"])$Vm[$R]=$S;else$lf[$R]=true;}}foreach($Vm
as$R=>$S){$F=0;$L[$R]["fields"]=[];foreach($xa[$R]as$n){$F+=1.25;$de[$R][$n["field"]]=$F;$L[$R]["fields"][$n["field"]]=$n;}foreach(adminer()->foreignKeys($R)as$X){if($X["db"]==""&&$X["ns"]==""&&!$lf[$X["table"]]){$we[$R][]=$X;$Fk[$X["table"]][$R]=[];}}}$e=[];$Ne=[];$Mo=[];$Ue=[];foreach(array_keys($L)as$B)schema_column($B,$Fk,$e);arsort($e);foreach($e
as$B=>$d){$Ch=null;foreach((array)idx($we,$B)as$X){if($X["table"]!=$B&&$L[$X["table"]])$Ch=($Ch===null?$e[$X["table"]]:min($Ch,$e[$X["table"]]));}$e[$B]=max($d,(int)$Ch-1);}$Xm=[];foreach($L
as$B=>$R){$d=$e[$B];$Ne[$d][]=$B;$ln=.75*strlen($B);foreach($R["fields"]as$n)$ln=max($ln,.65*strlen($n["field"]));$Xm[$B]=ceil($ln)+1;$Mo[$d]=max(idx($Mo,$d,0),$Xm[$B]);}foreach($we
as$B=>$wo){foreach($wo
as$X){$Te=$e[$B]+(idx($e,$X["table"],$e[$B])>$e[$B]?1:0);$Ue[$Te]=idx($Ue,$Te,0)+1;}}ksort($Ne);$jf=0;$Lo=0;$Kb=0;$dk=null;$Om=[];foreach($Ne
as$d=>$T){if($dk!==null){$Kb=round($Kb+$Mo[$dk]+1.7+idx($Ue,$d,0)*.1,1);$C=[];foreach($T
as$B){$Dm=0;$jc=0;$Wh=array_keys((array)idx($Fk,$B));foreach((array)idx($we,$B)as$X)$Wh[]=$X["table"];foreach($Wh
as$Ph){if($L[$Ph]&&$e[$Ph]<$d){$Dm+=$L[$Ph]["pos"][0];$jc++;}}$C[$B]=($jc?$Dm/$jc:$jf);}asort($C);$T=array_keys($C);}$wn=0;foreach($T
as$B){$F=1.25*count($L[$B]["fields"]);$L[$B]["pos"]=($Sm[$B]?:[$wn,$Kb]);$Om[$B]=$L[$B]["pos"][1];$wn+=2.5+$F;$jf=max($jf,$L[$B]["pos"][0]+2.5+$F);$Lo=max($Lo,round($L[$B]["pos"][1]+$Mo[$d],1));if(!$Sm[$B])$Tm[]="\n\t'".js_escape($B)."': [ ".$L[$B]["pos"][0].", ".$L[$B]["pos"][1]." ]";}$dk=$d;}$Ig=[];$Ua=[];foreach($we
as$B=>$wo){foreach($wo
as$X){$dn=idx($Om,$X["table"],$Om[$B]);$fm=$Om[$B]+$Mo[$e[$B]];$Xk=($dn-1>$fm);$Gg=($Xk?$fm+1:min($Om[$B],$dn)-1);$Ta=idx($Ua,(string)$Gg,0);$Ua[(string)$Gg]=$Ta+1;$Gg=round($Xk?min($Gg+$Ta*.1,$dn-1):$Gg-$Ta*.1,1);while($Ig[(string)$Gg])$Gg-=.0001;$L[$B]["references"][$X["table"]][(string)$Gg]=[$X["source"],$X["target"]];$Fk[$X["table"]][$B][(string)$Gg]=$X["target"];$Ig[(string)$Gg]=true;}}echo'<div id="schema" style="height: ',$jf,'em; width: ',$Lo,'em;">
<script',nonce(),'>
const tablePos = {',implode(",",$Um)."\n",'};
const tablePosDefault = {',implode(",",$Tm)."\n",'};
const em = qs(\'#schema\').offsetHeight / ',$jf,';
document.onmousemove = schemaMousemove;
document.onmouseup = event => schemaMouseup(event, \'',js_escape(DB),'\');
</script>
';foreach($L
as$B=>$R){echo"<div class='table'".on('mousedown','schemaMousedown')." style='top: ".$R["pos"][0]."em; left: ".$R["pos"][1]."em; width: ".$Xm[$B]."em;'>",'<a href="'.h(ME).'table='.url_escape($B).'"><b>'.h($B)."</b></a>";foreach($R["fields"]as$n){$X='<span'.type_class($n["type"]).' title="'.h($n["type"].($n["length"]?"($n[length])":"").($n["null"]?" NULL":'')).'">'.h($n["field"]).'</span>';echo"<br>".($n["primary"]?"<i>$X</i>":$X);}foreach((array)$R["references"]as$en=>$Hk){foreach($Hk
as$Gg=>$Ck){$Hg=$Gg-$R["pos"][1];$Am=($Hg>0?"left: 100%; width: calc($Hg"."em - 100%)":"left: $Hg"."em");$Lo=($Hg>0?"100%":(-$Hg)."em");$s=0;foreach($Ck[0]as$em)echo"\n<div class='references' title='".h($en)."' id='refs$Gg-".($s++)."' style='$Am"."; top: ".$de[$B][$em]."em; padding-top: .5em;'>"."<div style='border-top: 1px solid gray; width: $Lo;'></div></div>";}}foreach((array)$Fk[$B]as$en=>$Hk){foreach($Hk
as$Gg=>$fn){$Hg=$Gg-$R["pos"][1];$s=0;foreach($fn
as$cn)echo"\n<div class='references arrow' title='".h($en)."' id='refd$Gg-".($s++)."' style='left: $Hg"."em; top: ".$de[$B][$cn]."em;'>"."<div style='height: .5em; border-bottom: 1px solid gray; width: ".(-$Hg)."em;'></div>"."</div>";}}echo"\n</div>\n";}foreach($L
as$B=>$R){foreach((array)$R["references"]as$en=>$Hk){if($L[$en]){foreach($Hk
as$Gg=>$Ck){$Dh=$jf;$jh=-10;foreach($Ck[0]as$x=>$em){$Tj=$R["pos"][0]+$de[$B][$em];$Uj=$L[$en]["pos"][0]+$de[$en][$Ck[1][$x]];$Dh=min($Dh,$Tj,$Uj);$jh=max($jh,$Tj,$Uj);}echo"<div class='references' id='refl$Gg' style='left: $Gg"."em; top: $Dh"."em; padding: .5em 0;'><div style='border-right: 1px solid gray; margin-top: 1px; height: ".($jh-$Dh)."em;'></div></div>\n";}}}}echo'</div>
<p class="links"><a href="',h(ME."schema=".url_escape($ca)),'" id="schema-link">Permanent link</a>
';}elseif(isset($_GET["dump"])){$a=$_GET["dump"];if($_POST&&!$m){$l=["auto_increment"=>''];foreach(["type","routine","event","trigger"]as$Fm){if(support($Fm))$l[$Fm."s"]='';}save_settings(array_intersect_key($_POST+$l,array_flip(["output","format","db_style","schema_style","table_style","data_style"])+$l),"adminer_export");$wa=(DB==""||$_GET["ns"]==="");$T=array_flip((array)$_POST["tables"])+array_flip((array)$_POST["data"]);$Sd=dump_headers((count($T)==1?key($T):DB),($wa||count($T)>1));$hg=preg_match('~sql~',$_POST["format"]);if($hg){echo"-- Adminer ".VERSION." ".get_driver(DRIVER)." ".str_replace("\n"," ",connection()->server_info)." dump\n\n";if(JUSH=="sql"){echo"SET NAMES utf8;
SET time_zone = '+00:00';
SET foreign_key_checks = 0;
".($_POST["data_style"]?"SET sql_mode = 'NO_AUTO_VALUE_ON_ZERO';
":"")."
";connection()->query("SET time_zone = '+00:00'");connection()->query("SET sql_mode = ''");}}$Am=$_POST["db_style"];$j=[DB];if(DB==""){$j=$_POST["databases"];if(is_string($j))$j=explode("\n",rtrim(str_replace("\r","",$j),"\n"));}foreach((array)$j
as$k){adminer()->dumpDatabase($k);if(connection()->select_db($k)){if($hg&&$Am)echo
use_sql($k,$Am).";\n\n";foreach(($_GET["ns"]===""?(array)$_POST["schemas"]:(DB!=""||!support("scheme")?[""]:adminer()->schemas()))as$L){if($L!=""){if(DB==""&&information_schema(DB,$L))continue;set_schema($L);}if($hg&&$_POST["schema_style"]&&function_exists('Adminer\use_schema_sql'))echo
use_schema_sql($_GET["ns"],$_POST["schema_style"]).";\n\n";$xm=($_POST["table_style"]||$_POST["data_style"]?table_status('',true):[]);$Rd=[];$vc=[];foreach($xm
as$B=>$S){if($wa||in_array($B,(array)$_POST["tables"]))$Rd[$B]=$S;if($wa||in_array($B,(array)$_POST["data"]))$vc[$B]=$S;}if($hg){if($_POST["table_style"]=="DROP+CREATE"&&function_exists('Adminer\drop_sql'))echo
drop_sql($Rd);if($_POST["data_style"]=="TRUNCATE+INSERT"&&function_exists('Adminer\truncate_all_sql')){$Kn=[];foreach($vc
as$B=>$S){if(!is_view($S)&&!($_POST["table_style"]=="DROP+CREATE"&&isset($Rd[$B])))$Kn[]=$B;}echo
truncate_all_sql($Kn);}$ij="";if($_POST["types"]){foreach(types()as$t=>$U){$Gc=type_definition($t);$qi=($Gc["kind"]=='d'?"DOMAIN":"TYPE");if($Gc["definition"])$ij
.=($Am!='DROP+CREATE'?"DROP $qi IF EXISTS ".table($U).";;\n":"")."CREATE $qi ".table($U)." $Gc[definition];\n\n";else$ij
.="-- Could not export type ".preg_replace('~[\r\n]+~',' ',$U)."\n\n";}}if($_POST["routines"]){foreach(routines()as$J){$B=$J["ROUTINE_NAME"];$al=$J["ROUTINE_TYPE"];$Of=routine($J["SPECIFIC_NAME"],$al);if($Of["definition"]!=""){$i=create_routine($al,["name"=>$B]+$Of);set_utf8mb4($i);$ij
.=($Am!='DROP+CREATE'?"DROP $al IF EXISTS ".table($B).";;\n":"")."$i;\n\n";}else$ij
.="-- Could not export ".strtolower($al)." ".preg_replace('~[\r\n]+~',' ',$B)."\n\n";}}if($_POST["events"]){foreach(get_rows("SHOW EVENTS",null,"-- ")as$J){$i=remove_definer(get_val("SHOW CREATE EVENT ".idf_escape($J["Name"]),3));set_utf8mb4($i);$ij
.=($Am!='DROP+CREATE'?"DROP EVENT IF EXISTS ".idf_escape($J["Name"]).";;\n":"")."$i;;\n\n";}}echo($ij&&JUSH=='sql'?"DELIMITER ;;\n\n$ij"."DELIMITER ;\n\n":$ij);}if($_POST["table_style"]||$_POST["data_style"]){$Bo=[];$Bj=[];$xk=[];foreach($xm
as$B=>$S){if(isset($xm[$S["partition_of"]]))$Bj[$S["partition_of"]][]=$B;else$xk[]=$B;}$Vi=[];while($xk){$B=array_shift($xk);$Vi[$B]=$xm[$B];$xk=array_merge((array)$Bj[$B],$xk);}foreach($Vi
as$B=>$S){$R=array_key_exists($B,$Rd);$tc=(array_key_exists($B,$vc)&&!array_intersect((array)$Bj[$B],array_keys($vc)));if($R||$tc){$tn=null;if($Sd=="tar"){$tn=new
TmpFile;ob_start([$tn,'write'],1e5);}adminer()->dumpTable($B,($R?$_POST["table_style"]:""),(is_view($S)?2:0));if(is_view($S))$Bo[]=$B;elseif($tc){$o=fields($B);$M=["*"];$gc=convert_fields($o,$o);if($gc)$M[]=substr($gc,2);adminer()->dumpData($B,$_POST["data_style"],"",$M);}if($hg&&$_POST["triggers"]&&$R&&($Jn=trigger_sql($B)))echo"\nDELIMITER ;;\n$Jn\nDELIMITER ;\n";if($Sd=="tar"){ob_end_flush();tar_file((DB!=""?"":"$k/")."$B.csv",$tn);}elseif($hg)echo"\n";}}if($hg&&$_POST["table_style"]&&function_exists('Adminer\foreign_keys_sql')){foreach($Rd
as$B=>$S){if(!is_view($S))echo
foreign_keys_sql($B);}}if($hg){foreach($Bo
as$Ao)adminer()->dumpTable($Ao,$_POST["table_style"],1);}if($Sd=="tar")echo
pack("x1024");}}}}adminer()->dumpFooter();exit;}page_header('Export',$m,($_GET["export"]!=""?["table"=>$_GET["export"]]:[]),h(DB));echo'
<form method="post">
<table class="layout">
';$zc=['','USE','DROP+CREATE','CREATE'];$ll=(JUSH=="mssql"?['','DROP+CREATE','CREATE']:$zc);$Wm=['','DROP+CREATE','CREATE'];$uc=['','TRUNCATE+INSERT','INSERT'];if(JUSH=="sql")$uc[]='INSERT+UPDATE';$J=get_settings("adminer_export");if(!$J)$J=["output"=>"text","format"=>"sql","db_style"=>(DB!=""?"":"CREATE"),"schema_style"=>"","table_style"=>"DROP+CREATE","data_style"=>"INSERT"];echo"<tr><th>".'Output'."<td>".html_radios("output",adminer()->dumpOutput(),$J["output"])."\n","<tr><th>".'Format'."<td>".html_radios("format",adminer()->dumpFormat(),$J["format"])."\n",(JUSH=="sqlite"?"":"<tr><th>".'Database'."<td>".html_select('db_style',$zc,$J["db_style"]).(support("type")?checkbox("types",1,$J["types"],'User types'):"").(support("routine")?checkbox("routines",1,$J["routines"],'Routines'):"").(support("event")?checkbox("events",1,$J["events"],'Events'):"")),(function_exists('Adminer\use_schema_sql')?"<tr><th>".'Schema'."<td>".html_select('schema_style',$ll,$J["schema_style"]):""),"<tr><th>".'Tables'."<td>".html_select('table_style',$Wm,$J["table_style"]).checkbox("auto_increment",1,$J["auto_increment"],'Auto Increment').(support("trigger")?checkbox("triggers",1,$J["triggers"],'Triggers'):""),"<tr><th>".'Data'."<td>".html_select('data_style',$uc,$J["data_style"]),'</table>
';adminer()->dumpPrint();echo'<p><input type=\'submit\' value=\'Export\'>
',input_token(),'
<table',on('click','dumpClick'),'>
';$bk=[];if($_GET["ns"]===""&&support("scheme")){echo"<thead><tr><th style='text-align: left;'>","<label class='block'><input type='checkbox' id='check-schemas' checked class='jsonly' title='".'All'."'".on('click','formCheck','^schemas\[').">".'Schema'."</label>","<tbody>\n";foreach(adminer()->schemas()as$L){if(!information_schema(DB,$L))echo"<tr><td>".checkbox("schemas[]",$L,true,$L,"","block")."\n";}}elseif(DB!=""){$vb=($a!=""?"":" checked");echo"<thead><tr>","<th style='text-align: left;'><label class='block'><input type='checkbox' id='check-tables'$vb class='jsonly' title='".'All'."'".on('click','formCheck','^tables\[').">".'Table'."</label>","<th style='text-align: right;'><label class='block'>".'Data'."<input type='checkbox' id='check-data'$vb class='jsonly' title='".'All'."'".on('click','formCheck','^data\[')."></label>","<tbody>\n";$Bo="";$Zm=tables_list();foreach($Zm
as$B=>$U){$ak=preg_replace('~_.*~','',$B);$vb=($a==""||$a==(substr($a,-1)=="%"?"$ak%":$B));$hk="<tr><td>".checkbox("tables[]",$B,$vb,$B,"","block");if($U!==null&&!preg_match('~table~i',$U))$Bo
.="$hk\n";else
echo"$hk<td align='right'><label class='block'><span id='Rows-".h($B)."'></span>".checkbox("data[]",$B,$vb)."</label>\n";$bk[$ak]++;}echo$Bo;if($Zm)echo
script("ajaxSetHtml('".js_escape(ME)."script=db');");}else{$j=adminer()->databases();echo"<thead><tr><th style='text-align: left;'>","<label class='block'>".($j?"<input type='checkbox' id='check-databases'".($a==""?" checked":"")." class='jsonly' title='".'All'."'".on('click','formCheck','^databases\[').">":"").'Database'."</label>","<tbody>\n";if($j){foreach($j
as$k){if(!information_schema($k)){$ak=preg_replace('~_.*~','',$k);echo"<tr><td>".checkbox("databases[]",$k,$a==""||$a=="$ak%",$k,"","block")."\n";$bk[$ak]++;}}}else
echo"<tr><td><textarea name='databases' rows='10' cols='20'></textarea>";}echo'</table>
</form>
';$me=true;foreach($bk
as$x=>$X){if($x!=""&&$X>1){echo($me?"<p>":" ")."<a href='".h(ME)."dump=".url_escape("$x%")."'>".h($x)."</a>";$me=false;}}}elseif(isset($_GET["privileges"])){page_header('Privileges');echo'<p class="links"><a href="'.h(ME).'user=">'.'Create user'."</a>";$H=connection()->query("SELECT User, Host FROM mysql.".(DB==""?"user":"db WHERE ".q(DB)." LIKE Db")." ORDER BY Host, User");$Le=$H;if(!$H)$H=connection()->query("SELECT SUBSTRING_INDEX(CURRENT_USER, '@', 1) AS User, SUBSTRING_INDEX(CURRENT_USER, '@', -1) AS Host");echo"<form><p>\n";hidden_fields_get();echo
input_hidden("db",DB),($Le?"":input_hidden("grant")),"<table class='odds'>\n","<thead><tr><th>".'Username'."<th>".'Server'."<td class='hover'><tbody>\n";$s=0;while($J=$H->fetch_assoc()){$t="user-".($s++);echo"<tr><td id='$t'>".h($J["User"]),"<td id='$t-host'>".h($J["Host"]),'<td class="hover"><a href="'.h(ME.'user='.url_escape($J["User"]).'&host='.url_escape($J["Host"])).'"'." id='$t-edit' aria-labelledby='$t-edit $t $t-host'>".'Edit'."</a>\n";}if(!$Le||DB!="")echo"<tr><td><input name='user' autocapitalize='off'>","<td><input name='host' value='localhost' autocapitalize='off'>","<td class='hover'><input type='submit' value='".'Edit'."'>\n";echo"</table>\n","</form>\n";}elseif(isset($_GET["sql"])){$Qg=driver()->lineComment();$gm="(?:\\s|\xEF\xBB\xBF|/\\*[\s\S]*?\\*/|(?:$Qg)[^\n]*\n?|--\r?\n)";$pm="~^(?:$gm|;)*+(ATTACH|VACUUM\\b.*\\bINTO)\\b~is";if(!$m&&$_POST["export"]&&JUSH=="sqlite"&&preg_match($pm,$_POST["query"],$A)!==0)$m=sprintf('%s queries are not supported.',preg_match('~ATTACH~i',$A[1])?'ATTACH':'VACUUM INTO');if(!$m&&$_POST["export"]){save_settings(["output"=>$_POST["output"],"format"=>$_POST["format"]],"adminer_import");dump_headers("sql");if($_POST["format"]=="sql")echo"$_POST[query]\n";else{adminer()->dumpTable("","");adminer()->dumpData("","table",$_POST["query"]);adminer()->dumpFooter();}exit;}if(!$m&&$_POST["val"]){$ra=0;$Bm=true;$mb=[];$il=0;foreach($_POST["val"]as$K)$il+=count($K);$Wa=$il>1&&driver()->begin();foreach($_POST["val"]as$Mm=>$K){$R=bracket_escape($Mm,true);$o=fields($R);$Nm=indexes($R);foreach($K
as$u=>$J){parse_str(bracket_escape($u,true),$Z);$Un=[];foreach($Z["where"]as$x=>$X)$Un[bracket_escape($x,true)]=$X;if(!$o||$Z["null"]||array_diff_key($Un,$o)||!unique_array($Un,$Nm)){$Bm=false;break
2;}$O=[];$M=[];foreach($J
as$qg=>$X){$x=bracket_escape($qg,true);$n=idx($o,$x);if(!$n){$Bm=false;break
3;}$O[idf_escape($x)]=(preg_match('~char|text~',$n["type"])||$X!=""?adminer()->processInput($n,$X):"NULL");$M[$qg]=$x;}$wk=where($Z,$o);if(!driver()->update($R,$O," WHERE $wk",0," ")){$Bm=false;break
2;}$ra+=connection()->affected_rows;$e=[];foreach($M
as$x)$e[]=idf_escape($x);$eo=driver()->select($R,$e,[$wk],$e);$di=($eo?$eo->fetch_row():[]);$lg=0;foreach($M
as$qg=>$x){$n=$o[$x];$_m=['type'=>(preg_match('~binary~',$n["type"])?'blob':$n["type"])];$mb["val[$Mm][$u][$qg]"]=select_value(idx($di,$lg++),"",$_m,null);}}}if($Wa&&$Bm)$Bm=driver()->commit();queries_redirect(null,lang_format(['%d item has been affected.','%d items have been affected.'],$ra),$Bm);if($Wa&&!$Bm)driver()->rollback();page_headers();page_messages($m);foreach($mb
as$B=>$X)echo"<div data-name='".h($B)."' hidden>$X</div>\n";exit;}restart_session();$pf=&get_session("queries");$of=&$pf[DB];if(!$m&&$_POST["clear"]){$of=[];redirect(remove_from_uri("history"));}stop_session();$pa=get_settings("adminer_import");if($_POST&&$pa)save_settings($pa,"adminer_import");page_header((isset($_GET["import"])?'Import':'SQL command'),$m);$Cd=0;function
query_error_line($in,$xi,$G,$Pg){return
substr_count(substr($in,0,$xi),"\n")+($Pg?:substr_count(substr($G,0,strspn($G," \t\r\n")),"\n")+1);}if(!$m&&$_POST&&!(isset($_GET["import"])&&adminer()->importProcess())){$Ic=driver()->delimiter;$_e=false;$p="";if(!isset($_GET["import"]))$G=$_POST["query"];elseif($_POST["webfile"]){$km=adminer()->importServerPath();$km=(file_exists($km)?$km:"compress.zlib://$km.gz");$p=basename($km);$_e=@fopen($km,"rb");$G=($_e?fread($_e,1e6):false);}else{$G=get_file("sql_file",true,$Ic);$p=implode(", ",(array)$_FILES["sql_file"]["name"]);}if(is_string($G)){if(($rh=ini_bytes("memory_limit"))!="-1")ini_set("memory_limit",max($rh,strval(2*strlen($G)+memory_get_usage()+8e6)));if($G!=""&&strlen($G)<1e6){$qk=$G.(preg_match("~$Ic\\s*\$~",$G)?"":$Ic);if(!$of||first(end($of))!=$qk){restart_session();$of[]=[$qk,time()];set_session("queries",$pf);stop_session();}}$xi=0;$uk=0;$ud=true;$ic=false;$yh=false;$h=connect();if($h&&DB!=""){$h->select_db(DB);if($_GET["ns"]!="")set_schema($_GET["ns"],$h);}$Mb=0;$Ed=[];$tj='[\'"'.(JUSH=="sql"?'`':(JUSH=="sqlite"?'`[':(JUSH=="mssql"?'[':''))).']|/\*|'.$Qg.'|$'.(JUSH=="pgsql"?'|\$([a-zA-Z]\w*)?\$':'');$yn=microtime(true);while($G!=""){if(!$xi&&preg_match("~^$gm*+DELIMITER\\s+(\\S+)~i",$G,$A)){$Ic=preg_quote($A[1]);$G=substr($G,strlen($A[0]));$uk+=strlen($A[0]);}elseif(!$xi&&JUSH=='pgsql'&&preg_match("~^($gm*+COPY\\s+)[^;]+\\s+FROM\\s+stdin;~i",$G,$A)){$Ic="\n\\\\\\.\r?\n";$ic=true;$xi=strlen($A[0]);}elseif(!$xi&&JUSH=='pgsql'&&preg_match("~^$gm*+\\\\connect[ \t][^\n]*~",$G,$A)){$Ic="\n";$yh=true;$xi=strlen($A[0]);}else{preg_match("($Ic\\s*|$tj)",$G,$A,PREG_OFFSET_CAPTURE,$xi);list($ye,$F)=$A[0];if(!$ye&&$_e&&!feof($_e))$G
.=fread($_e,1e5);else{if(!$ye&&rtrim($G)=="")break;$xi=$F+strlen($ye);if($ye&&!preg_match("(^$Ic)",$ye)){$gb=driver()->hasCStyleEscapes()||(JUSH=="pgsql"&&($F>0&&strtolower($G[$F-1])=="e"));$Jj=($ye=='/*'?'\*/':($ye=='['?']':(preg_match("~^(?:$Qg)~",$ye)?"\n":preg_quote($ye).($gb?'|\\\\.':''))));while(preg_match("($Jj|\$)s",$G,$A,PREG_OFFSET_CAPTURE,$xi)){$jl=$A[0][0];if(!$jl&&$_e&&!feof($_e))$G
.=fread($_e,1e5);else{$xi=$A[0][1]+strlen($jl);if(!$jl||$jl[0]!="\\")break;}}}else{$qk=substr($G,0,$F+($ic?3:0));$G=substr($G,$xi);$rk=$uk;$uk+=$xi;$xi=0;if($ic||$yh){$Ic=driver()->delimiter;$ic=false;$yh=false;}$Eb="<code class='jush-".JUSH."'>".adminer()->sqlCommandQuery($qk)."</code>";if(preg_match("~^$gm*+\$~",$qk)&&!preg_match('~/\*M?!~',$qk)){echo($_POST["only_errors"]?"":"<pre>$Eb</pre>\n");continue;}$ud=false;$Mb++;$hk="<pre id='sql-$Mb'>$Eb</pre>\n";if(JUSH=="sqlite"&&preg_match($pm,$qk,$A)!==0){echo$hk,"<p class='error'>".sprintf('%s queries are not supported.',preg_match('~ATTACH~i',$A[1])?'ATTACH':'VACUUM INTO')."\n";$Ed[]=" <a href='#sql-$Mb'>$Mb</a>";if(!$Cd&&!isset($_GET["import"]))$Cd=query_error_line($_POST["query"],$rk,$qk,0);if($_POST["error_stops"])break;}else{if(!$_POST["only_errors"]){echo$hk;ob_flush();flush();}$tm=microtime(true);if(JUSH=="pgsql"&&preg_match("~^$gm*+\\\\connect\\s+(\"(?:[^\"]|\"\")+\"|[^\\s\";]+)\\s*;*\\s*\$~",$qk,$A)){$k=idf_unescape($A[1]);if(connection()->select_db($k)){if($h)$h->select_db($k);echo($_POST["only_errors"]?"":"<p class='message'>".'Database'.": ".h($k)." <span class='time'>(".format_time($tm).")</span>\n");continue;}}elseif(connection()->multi_query($qk)&&$h&&preg_match("~^$gm*+USE\\b~i",$qk))$h->query($qk);do{$H=connection()->store_result();if(connection()->error){echo($_POST["only_errors"]?$hk:""),"<p class='error'>".'Error in query'.(connection()->errno?" (".connection()->errno.")":"").": ".adminer()->error()."\n";$Ed[]=" <a href='#sql-$Mb'>$Mb</a>";if(!$Cd&&!isset($_GET["import"]))$Cd=query_error_line($_POST["query"],$rk,$qk,driver()->errorLine($qk));if($_POST["error_stops"])break
2;}else{$_=ME."sql=".url_escape(trim($qk));$mn=" <span class='time'>(".format_time($tm).")</span>".(strlen($_)<adminer()->sqlUrlLength()-100?" <a href='".h($_)."'>".'Edit'."</a>":"");$ra=connection()->affected_rows;$Fo=($_POST["only_errors"]?"":driver()->warnings());$Go="warnings-$Mb";if($Fo)$mn
.=", <a href='#$Go' class='toggle'>".'Warnings'."</a>";$Pd="";$Qd="explain-$Mb";if(is_object($H)){$z=$_POST["limit"];$oi=$z;$ld=!$_POST["only_errors"];if($ld)echo"<form method='post'>\n";$Yi=print_select_result($H,$h,[],$oi,$ld);if(!$_POST["only_errors"]){$oi=max($H->num_rows,$oi);echo"<p class='sql-footer'>".($oi?($z&&$oi>$z?sprintf('%d / ',$z):"").lang_format(['%d row','%d rows'],$oi):""),$mn;if($h&&preg_match("~^($gm|\\()*+SELECT\\b~i",$qk)&&($Pd=adminer()->explain($h,$qk,$Yi))!="")echo", <a href='#$Qd' class='toggle'>Explain</a>";if($ld)echo", <input type='submit' name='save' value='".'Save'."' class='jsonly' disabled"." title='".'Ctrl+click on a value to modify it.'."'".on('click','sqlSave','Saving…').">";$t="export-$Mb";echo", <a href='#$t' class='toggle'>".'Export'."</a><span id='$t' class='hidden'>: ".html_select("output",adminer()->dumpOutput(),$pa["output"])." ".html_select("format",adminer()->dumpFormat(),$pa["format"]).input_hidden("query",$qk)."<input type='submit' name='export' value='".'Export'."'".($z?"":on('click','sqlExport')).">".input_token()."</span>\n"."</form>\n";}}else{if(preg_match("~^$gm*+(CREATE|DROP|ALTER)$gm++(DATABASE|SCHEMA)\\b~i",$qk)){restart_session();set_session("dbs",null);stop_session();}if(!$_POST["only_errors"])echo"<p class='message' title='".h(connection()->info)."'>".lang_format(['Query executed OK, %d row affected.','Query executed OK, %d rows affected.'],$ra)."$mn\n";}echo($Fo?"<div id='$Go' class='hidden'>\n$Fo</div>\n":""),($Pd!=""?"<div id='$Qd' class='hidden explain'>\n$Pd</div>\n":"");}$tm=microtime(true);}while(connection()->next_result());}}}}}if($ud)echo"<p class='message'>".'No commands to execute.'."\n";else{$Ef=connection()->inTransaction();driver()->rollback();if($Ef)echo"<pre><code class='jush-".JUSH."'>ROLLBACK".(JUSH=="mssql"?" TRANSACTION":"")." -- Adminer</code></pre>\n";if($_POST["only_errors"])echo"<p class='message'>".($p!=""?"<b>".h($p).":</b> ":"").lang_format(['%d query executed OK.','%d queries executed OK.'],$Mb-count($Ed))," <span class='time'>(".format_time($yn).")</span>\n";elseif($Ed&&$Mb>1)echo"<p class='error'>".'Error in query'.": ".implode("",$Ed)."\n";}}else
echo"<p class='error'>".upload_error($G)."\n";}echo'
<form method="post" enctype="multipart/form-data" id="form"';$fo="";if(!isset($_GET["import"]))echo
on('submit','sqlSubmit',remove_from_uri("sql|limit|error_stops|only_errors|history"),adminer()->sqlUrlLength());else
echo
on_upload_progress($fo);echo'>
';$Md="<input type='submit' value='".'Execute'."' title='Ctrl+Enter'>";if(!isset($_GET["import"])){$qk=$_GET["sql"];if($_POST)$qk=$_POST["query"];elseif($_GET["history"]=="all")$qk=$of;elseif($_GET["history"]!="")$qk=idx($of[$_GET["history"]],0);echo"<p>";textarea("query",$qk,20,80,JUSH,$Cd,"title");echo($_POST?"":script("qs('textarea').focus();")),"<p>";adminer()->sqlPrintAfter();echo"$Md\n","<label>".'Limit rows'.": <input type='number' name='limit' class='size' value='".h($_POST?$_POST["limit"]:$_GET["limit"])."'></label>\n";}else{$Ve=(extension_loaded("zlib")?"[.gz]":"");echo"<fieldset><legend>".'File upload'."</legend><div>",($fo?input_hidden(ini_get("session.upload_progress.name"),$fo):""),"<label for='sql-file'>SQL$Ve</label>: ".file_input(" name='sql_file[]' id='sql-file' multiple","\n$Md"),($fo?" <progress class='jsonly hidden' max='1' value='0'></progress>":""),"</div></fieldset>\n";$Bf=adminer()->importServerPath();if($Bf)echo"<fieldset><legend>".'From server'."</legend><div>",sprintf('Webserver file %s',"<code>".h($Bf)."$Ve</code>")," <input type='submit' name='webfile' value='".'Run file'."'>","</div></fieldset>\n";adminer()->importPrint();echo"<p>";}echo
checkbox("error_stops",1,($_POST?$_POST["error_stops"]:isset($_GET["import"])||$_GET["error_stops"]),'Stop on error')."\n",checkbox("only_errors",1,($_POST?$_POST["only_errors"]:isset($_GET["import"])||$_GET["only_errors"]),'Show only errors')."\n",input_token();if(!isset($_GET["import"])&&$of){print_fieldset("history",'History',$_GET["history"]!="");for($X=end($of);$X;$X=prev($of)){$x=key($of);list($qk,$mn,$qd)=$X;$t="history-$x";echo'<div><a href="'.h(ME."sql=&history=$x")."\" class='hover' id='$t' aria-labelledby='$t $t-query'>".'Edit'."</a>"." <span class='time' title='".@date('Y-m-d',$mn)."'>".@date("H:i:s",$mn)."</span>"." <code class='sql jush-".JUSH."' id='$t-query'>".shorten_utf8(preg_replace('~\s+~',' ',ltrim(preg_replace("~^(?:$Qg).*~m",'',$qk))),80,"</code>").($qd?" <span class='time'>($qd)</span>":"")."</div>\n";}echo"<input type='submit' name='clear' value='".'Clear'."'>\n","<a href='".h(ME."sql=&history=all")."'>".'Edit all'."</a>\n","</div></fieldset>\n";}echo'</form>
';}elseif(isset($_GET["edit"])){$a=$_GET["edit"];$o=fields($a);$Z=(isset($_GET["select"])?($_POST["check"]&&count($_POST["check"])==1?where_check($_POST["check"][0],$o):""):where($_GET,$o));$co=(isset($_GET["select"])?$_POST["edit"]:$Z);foreach($o
as$B=>$n){if((!$co&&!isset($n["privileges"]["insert"]))||adminer()->fieldName($n)=="")unset($o[$B]);}if($_POST&&!$m&&!isset($_GET["select"])){$Vg=relative_uri((string)$_POST["referer"]);if($_POST["insert"])$Vg=($co?null:relative_uri());elseif(!preg_match('~^.+&select=.+$~',$Vg))$Vg=ME."select=".url_escape($a);$w=indexes($a);$Vn=unique_array($_GET["where"],$w);$wk="\nWHERE $Z";if(isset($_POST["delete"]))queries_redirect($Vg,'Item has been deleted.',driver()->delete($a,$wk,$Vn?0:1));else{$O=[];foreach($o
as$B=>$n){$X=process_input($n);if($X!==false&&$X!==null)$O[idf_escape($B)]=$X;}if($co){if(!$O)redirect($Vg);queries_redirect($Vg,'Item has been updated.',driver()->update($a,$O,$wk,$Vn?0:1));if(is_ajax()){page_headers();page_messages($m);exit;}}else{$H=driver()->insert($a,$O);$Fg=($H?last_id($H):0);queries_redirect($Vg,sprintf('Item%s has been inserted.',($Fg?" $Fg":"")),$H);}}}$J=null;$G="";$mn="";if($Z){$M=[];$yl=["*"];foreach($o
as$B=>$n){if(isset($n["privileges"]["select"])){$Fa=($_POST["clone"]&&$n["auto_increment"]?"''":convert_field($n));$d=($Fa?"$Fa AS ":"").idf_escape($B);$M[]=$d;if($Fa)$yl[]=$d;}}$J=[];if(!support("table")){$M=["*"];$yl=$M;}if($M){$tm=microtime(true);$H=driver()->select($a,$M,[$Z],$M,[],(isset($_GET["select"])?2:1));$G=str_replace("SELECT ".implode(", ",$M),"SELECT ".implode(", ",$yl),driver()->query);$mn=format_time($tm);if(!$H)$m=adminer()->error();else{$J=$H->fetch_assoc();if(!$J)$J=false;}if(isset($_GET["select"])&&(!$J||$H->fetch_assoc()))$J=null;}}if(!$o&&driver()->primary!=""){if(!$Z){$H=driver()->select($a,["*"],[],["*"]);$J=($H?$H->fetch_assoc():false);if(!$J)$J=[driver()->primary=>""];}if($J){foreach($J
as$x=>$X){if(!$Z)$J[$x]=null;$o[$x]=["field"=>$x,"null"=>($x!=driver()->primary),"auto_increment"=>($x==driver()->primary)];}}}if($_POST["save"]){$Vj=[];foreach((array)$_POST["fields"]as$x=>$X)$Vj[bracket_escape($x,true)]=$X;$J=$Vj+($J?$J:[]);}edit_form($a,$o,$J,$co,$m,$G,$mn);}elseif(isset($_GET["create"])){function
referencable_primary($Al){$I=[];foreach(table_status('',true)as$Qm=>$R){if($Qm!=$Al&&!$R["dependent"]&&fk_support($R)){foreach(fields($Qm)as$n){if($n["primary"]){if($I[$Qm]){unset($I[$Qm]);break;}$I[$Qm]=$n;}}}}return$I;}$a=$_GET["create"];$yj=driver()->partitionBy;$Cj=($yj&&$a!=""?driver()->partitionsInfo($a):[]);$Ek=referencable_primary($a);$we=[];foreach($Ek
as$Qm=>$n)$we[str_replace("`","``",$Qm)."`".str_replace("`","``",$n["field"])]=$Qm;$cj=[];$S=[];$ki=false;if($a!=""){$cj=fields($a);$S=table_status1($a);$ki=(count($S)<2);}$za=($a==""||driver()->supportsAlterTable($S));$J=$_POST;$J["fields"]=(array)$J["fields"];if($J["auto_increment_col"])$J["fields"][$J["auto_increment_col"]]["auto_increment"]=true;if($_POST&&!$m)save_settings(["comments"=>$_POST["comments"],"defaults"=>$_POST["defaults"]]);if($_POST&&!process_fields($J["fields"])&&!$m){if($_POST["drop"])queries_redirect(substr(ME,0,-1),'Table has been dropped.',drop_tables([$a]));else{$o=[];$xa=[];$jo=false;$ue=[];$bj=reset($cj);$ta=" FIRST";foreach($J["fields"]as$n){$q=$we[$n["type"]];$Mn=($q!==null?$Ek[$q]:$n);if($n["field"]!=""){if(!$n["generated"])$n["default"]=null;$n["default_sql"]=($n["generated"]=="DEFAULT SQL");$mk=process_field($n,$Mn);$xa[]=[$n["orig"],$mk,$ta];if(!$bj||$mk!==process_field($bj,$bj)){$o[]=[$n["orig"],$mk,$ta];if($n["orig"]!=""||$ta||(JUSH=="sqlite"&&$n["comment"]!=""))$jo=true;}if($q!==null)$ue[idf_escape($n["field"])]=($a!=""&&JUSH!="sqlite"?"ADD":" ").format_foreign_key(['table'=>$we[$n["type"]],'source'=>[$n["field"]],'target'=>[$Mn["field"]],'on_delete'=>$n["on_delete"],],object_name("FOREIGN",trim($J["name"]),[$n["field"]]));$ta=" AFTER ".idf_escape($n["field"]);}elseif($n["orig"]!=""){$jo=true;$o[]=[$n["orig"]];}if($n["orig"]!=""){$bj=next($cj);if(!$bj)$ta="";}}$Aj=[];if(in_array($J["partition_by"],$yj)){foreach($J
as$x=>$X){if(preg_match('~^partition~',$x))$Aj[$x]=$X;}foreach($Aj["partition_names"]as$x=>$B){if($B==""){unset($Aj["partition_names"][$x]);unset($Aj["partition_values"][$x]);}}$Aj["partition_names"]=array_values($Aj["partition_names"]);$Aj["partition_values"]=array_values($Aj["partition_values"]);if($Aj==$Cj)$Aj=[];}elseif(preg_match("~partitioned~",$S["Create_options"]))$Aj=null;$th='Table has been altered.';if($a==""){cookie("adminer_engine",$J["Engine"]);$th='Table has been created.';}$B=trim($J["name"]);$Vg=ME.(support("table")?"table=":"select=").url_escape($B);$f=($J["Comment"]!=$S["Comment"]?$J["Comment"]:null);$xd=($J["Engine"]&&$J["Engine"]!=$S["Engine"]?$J["Engine"]:"");$H=alter_table($a,$B,(JUSH=="sqlite"&&($jo||$ue||$f!==null||$xd)?$xa:$o),$ue,$f,$xd,($J["Collation"]&&$J["Collation"]!=$S["Collation"]?$J["Collation"]:""),($J["Auto_increment"]!=""?number($J["Auto_increment"]):""),$Aj);if($H&&!Queries::$queries&&$a!=""&&!$o&&!$ue)redirect($Vg);queries_redirect($Vg,$th,$H);}}$vm=($a!=""?"alter":"create");page_header(($a!=""?'Alter table':'Create table'),$m,["table"=>$a],h($a),$ki,doc_link(['sql'=>"$vm-table.html",'mariadb'=>($a!=""?"$vm-table":""),'pgsql'=>"sql-$vm"."table.html",'cockroach'=>"$vm-table",'mssql'=>"t-sql/statements/$vm-table-transact-sql",'sqlite'=>"lang_{$vm}table.html",'oracle'=>"sqlrf/".strtoupper($vm)."-TABLE.html",]));if(!$_POST){$Qn=driver()->types();$J=["Engine"=>$_COOKIE["adminer_engine"],"fields"=>[["field"=>"","type"=>(isset($Qn["int"])?"int":(isset($Qn["integer"])?"integer":"")),"on_update"=>""]],"partition_names"=>[""],];if($a!=""){$J=$S;$J["name"]=$a;$J["fields"]=[];if(!$_GET["auto_increment"])$J["Auto_increment"]="";foreach($cj
as$n){if($n["generated"])$n["default"]=ltrim($n["default"]);$n["generated"]=$n["generated"]?:(isset($n["default"])?($n["default_sql"]?"DEFAULT SQL":"DEFAULT"):"");$J["fields"][]=$n;}if($yj){$J+=$Cj;$J["partition_names"][]="";$J["partition_values"][]="";}}}$Ib=flat_collations();$yd=driver()->engines();foreach($yd
as$xd){if(!strcasecmp($xd,$J["Engine"])){$J["Engine"]=$xd;break;}}$eh=max_input_vars(13,20);if($eh){$lf=(count($J["fields"])>$eh?"":" hidden");echo"<p".($lf?" id='max-fields' data-columns='$eh'":"")." class='error$lf'>".max_input_vars_error()."\n";}echo'
<form method="post" id="form">
<p>
';if(support("columns")||$a==""){echo'Table name'.": <input name='name'".($a==""&&!$_POST?" autofocus":"")." data-maxlength='64' value='".h($J["name"])."' autocapitalize='off'>\n",(!$za?h($S["Engine"])."\n":($yd?html_select("Engine",[""=>"(".'engine'.")"]+$yd,$J["Engine"],on('change','helpClose').on_help_value())."\n":""));if($Ib)echo"<datalist id='collations'>".optionlist($Ib)."</datalist>\n",(preg_match("~sqlite|mssql~",JUSH)?"":"<input list='collations' name='Collation' value='".h($J["Collation"])."' placeholder='(".'collation'.")'>\n");echo"<input type='submit' value='".'Save'."'>\n";}if(support("columns")&&$za){echo"<div class='scrollable'>\n","<table id='edit-fields' class='nowrap'>\n";edit_fields($J["fields"],$Ib,"TABLE",$we);echo"</table>\n",script("editFields();"),"</div>\n<p>\n",'Auto Increment'.": <input type='number' name='Auto_increment' class='size' value='".h($J["Auto_increment"])."'>\n",checkbox("defaults",1,($_POST?$_POST["defaults"]:get_setting("defaults")),'Default values',on('click','columnShowClick',6),"jsonly");$Pb=($_POST?$_POST["comments"]:get_setting("comments"));if(support("comment")){echo
checkbox("comments",1,$Pb,'Comment',on('click','editingCommentsClick',true),"jsonly").' ';$c=" name='Comment' data-maxlength='".(min_version(5.5)?2048:60)."'".($Pb?"":" class='hidden'");echo
adminer()->commentInput('TABLE',$c,$J["Comment"]);}echo'<p>
<input type=\'submit\' value=\'Save\'>
';}echo'
';if($a!="")echo'<input type=\'submit\' name=\'drop\' value=\'Drop\'',confirm(sprintf('Drop %s?',$a)),'>
';if($yj&&(JUSH=='sql'||$a=="")){$zj=preg_match('~RANGE|LIST~',$J["partition_by"]);print_fieldset("partition",'Partition by',$J["partition_by"]);echo"<p>".html_select("partition_by",array_merge([""],$yj),$J["partition_by"],on('change','partitionByChange').on_help_value('.','PARTITION BY $&'))."\n","(<input name='partition' value='".h($J["partition"])."'>)\n",'Partitions'.": <input type='number' name='partitions' class='size".($zj||!$J["partition_by"]?" hidden":"")."' value='".h($J["partitions"])."'>\n","<table id='partition-table'".($zj?"":" class='hidden'").">\n","<thead><tr><th>".'Partition name'."<th>".'Values'."<tbody>\n";foreach($J["partition_names"]as$x=>$X)echo'<tr>','<td><input name="partition_names[]" value="'.h($X).'" autocapitalize="off"'.($x==count($J["partition_names"])-1?on('input','partitionNameChange'):'').'>','<td><input name="partition_values[]" value="'.h(idx($J["partition_values"],$x)).'">';echo"</table>\n</div></fieldset>\n";}echo
input_token(),'</form>
';}elseif(isset($_GET["indexes"])){$a=$_GET["indexes"];$Kf=["PRIMARY","UNIQUE","INDEX"];$S=table_status1($a,true);$Hf=driver()->indexAlgorithms($S);if(preg_match('~MyISAM|M?aria'.(min_version(5.6,'10.0.5')?'|InnoDB':'').'~i',$S["Engine"]))$Kf[]="FULLTEXT";if(preg_match('~MyISAM|M?aria'.(min_version(5.7,'10.2.2')?'|InnoDB':'').'~i',$S["Engine"]))$Kf[]="SPATIAL";if(min_version('',11.7)&&preg_match('~MyISAM|InnoDB~i',$S["Engine"]))$Kf[]="VECTOR";$w=indexes($a);$o=fields($a);$fk=[];if(JUSH=="mongo"){$fk=$w["_id_"];unset($Kf[0]);unset($w["_id_"]);}$J=$_POST;if($J)save_settings(["index_options"=>$J["options"]]);if($_POST&&!$m&&!$_POST["add"]&&!$_POST["drop_col"]){$b=[];foreach($J["indexes"]as$v){$B=$v["name"];if(in_array($v["type"],$Kf)){$e=[];$Mg=[];$Mc=[];$Li=[];$If=(support("partial_indexes")?$v["partial"]:"");$Gf=(in_array($v["algorithm"],$Hf)?$v["algorithm"]:"");$O=[];ksort($v["columns"]);foreach($v["columns"]as$x=>$d){if($d!=""){$y=idx($v["lengths"],$x);$Kc=idx($v["descs"],$x);$Ki=idx($v["opclasses"],$x);$O[]=($o[$d]?idf_escape($d):$d).($y?"(".(+$y).")":"").($Ki!=""?" ".idf_escape($Ki):"").($Kc?" DESC":"");$e[]=$d;$Mg[]=($y?:null);$Mc[]=$Kc;$Li[]="$Ki";}}$Nd=$w[$B];if($Nd){ksort($Nd["columns"]);ksort($Nd["lengths"]);ksort($Nd["descs"]);if($v["type"]==$Nd["type"]&&array_values($Nd["columns"])===$e&&(!$Nd["lengths"]||array_values($Nd["lengths"])===$Mg)&&array_values($Nd["descs"])===$Mc&&(!$Nd["opclasses"]||array_values($Nd["opclasses"])===$Li)&&$Nd["partial"]==$If&&(!$Hf||$Nd["algorithm"]==$Gf)&&!$Nd["invalid"]){unset($w[$B]);continue;}}if($e)$b[]=[$v["type"],$B,$O,$Gf,$If];}}foreach($w
as$B=>$Nd)$b[]=[$Nd["type"],$B,"DROP"];if(!$b)redirect(ME."table=".url_escape($a));queries_redirect(ME."table=".url_escape($a),'Indexes have been altered.',alter_indexes($a,$b));}page_header('Indexes',$m,["table"=>$a],h($a),false,doc_link(['sql'=>"create-index.html",'pgsql'=>"sql-createindex.html",'cockroach'=>"create-index",'mssql'=>"t-sql/statements/create-index-transact-sql",'sqlite'=>"lang_createindex.html",'oracle'=>"sqlrf/CREATE-INDEX.html",]));$fe=array_keys($o);if($_POST["add"]){foreach($J["indexes"]as$x=>$v){if($v["columns"][count($v["columns"])]!="")$J["indexes"][$x]["columns"][]="";}$v=end($J["indexes"]);if($v["type"]||array_filter($v["columns"],'strlen'))$J["indexes"][]=["columns"=>[1=>""]];}if(!$J){foreach($w
as$x=>$v){$w[$x]["name"]=$x;$w[$x]["columns"][]="";}$w[]=["columns"=>[1=>""]];$J["indexes"]=$w;}$Mg=(JUSH=="sql"||JUSH=="mssql");$Li=driver()->indexOpclasses();$Vl=($_POST?$_POST["options"]:get_setting("index_options"));$Rh=[];foreach($Kf
as$U)$Rh[$U]=str_replace("{table}",$a,adminer()->namePattern($U));echo'
<form method="post">
<div class="scrollable">
<table class="nowrap odds">
<thead><tr>
<th id="label-type">Index Type
';$_f=" class='idxopts".($Vl?"":" hidden")."'";if($Hf)echo"<th id='label-algorithm'$_f>".'Algorithm'.doc_link(['sql'=>'create-index.html#create-index-storage-engine-index-types','mariadb'=>'storage-engine-index-types/','pgsql'=>'indexes-types.html','cockroach'=>'create-index#parameters',]);echo'<th><input type="submit" hidden>','Columns'.($Mg?"<span$_f> (".'length'.")</span>":"");if($Mg||support("descidx"))echo
checkbox("options",1,$Vl,'Options',on('click','indexOptionsShow'),"jsonly")."\n";echo'<th id="label-name">Name
';if(support("partial_indexes"))echo"<th id='label-condition'$_f>".'Condition';echo'<td><noscript>',icon("plus","add[0]","+",'Add next'),'</noscript>
<tbody>
';if($fk){echo"<tr><td>PRIMARY<td>";foreach($fk["columns"]as$x=>$d)echo
select_input(" disabled",array_combine($fe,$fe),$d),"<label><input disabled type='checkbox'>".'descending'."</label> ";echo"<td><td>\n";}$lg=1;foreach($J["indexes"]as$v){if(!$_POST["drop_col"]||$lg!=key($_POST["drop_col"])){echo"<tr><td>".html_select("indexes[$lg][type]",[-1=>""]+$Kf,$v["type"],on('change','indexesChangeType',$Rh),"label-type");if($Hf)echo"<td$_f>".html_select("indexes[$lg][algorithm]",array_merge([""],$Hf),$v['algorithm'],"","label-algorithm");echo"<td>";ksort($v["columns"]);$s=1;foreach($v["columns"]as$x=>$d){echo"<span>".select_input(" name='indexes[$lg][columns][$s]' title='".'Column'."'".on('change','indexesChangeColumn',$Rh),($o&&($d==""||$o[$d])?array_combine($fe,$fe):[]),$d)," <span$_f>",($Mg?"<input type='number' name='indexes[$lg][lengths][$s]' class='size' value='".h(idx($v["lengths"],$x))."' title='".'Length'."'>":"");if($Li){$Ki=idx($v["opclasses"],$x);echo
html_select("indexes[$lg][opclasses][$s]",[""=>"(".'operator class'.")"]+array_combine($Li,$Li)+($Ki!=""?[$Ki=>$Ki]:[]),$Ki),doc_link(['pgsql'=>'indexes-opclass.html']);}echo(support("descidx")?checkbox("indexes[$lg][descs][$s]",1,idx($v["descs"],$x),'descending'):""),"<br>","</span></span>";$s++;}echo"<td><input name='indexes[$lg][name]' value='".h($v["name"])."' autocapitalize='off' aria-labelledby='label-name'>\n";if(support("partial_indexes"))echo"<td$_f><input name='indexes[$lg][partial]' value='".h($v["partial"])."' autocapitalize='off' aria-labelledby='label-condition'>\n";echo"<td>".icon("cross","drop_col[$lg]","x",'Remove',on('click','editingRemoveRow','indexes$1[type]')),(idx($w[$v["name"]],"invalid")?" <span class='error'>INVALID</span>":""),"\n";}$lg++;}echo'</table>
</div>
<p>
<input type=\'submit\' value=\'Save\'>
';if(support("concurrent_indexes"))echo
checkbox("concurrently",1,$_POST["concurrently"],"concurrently").doc_link(['pgsql'=>'sql-createindex.html#SQL-CREATEINDEX-CONCURRENTLY'])."\n";echo
input_token(),'</form>
';}elseif(isset($_GET["database"])){$J=$_POST;if($_POST&&!$m&&!$_POST["add"]){$B=trim($J["name"]);if($_POST["drop"]){$_GET["db"]="";queries_redirect(remove_from_uri("db|database"),'Database has been dropped.',drop_databases([DB]));}elseif($B!==DB){if(DB!=""){$_GET["db"]=$B;queries_redirect(preg_replace('~&db=[^&]*~','',ME)."db=".url_escape($B),'Database has been renamed.',rename_database($B,(string)$J["collation"]));}else{$j=explode("\n",str_replace("\r","",$B));$Bm=true;$Dg="";foreach($j
as$k){if(count($j)==1||$k!=""){if(!create_database($k,(string)$J["collation"]))$Bm=false;$Dg=$k;}}restart_session();set_session("dbs",null);queries_redirect(preg_replace('~&db=[^&]*~','',ME)."db=".url_escape($Dg),'Database has been created.',$Bm);}}else{if(!$J["collation"])redirect(substr(ME,0,-1));query_redirect("ALTER DATABASE ".idf_escape($B).(preg_match('~^[a-z0-9_]+$~i',$J["collation"])?" COLLATE $J[collation]":""),substr(ME,0,-1),'Database has been altered.');}}$vm=(DB!=""?"alter":"create");page_header(DB!=""?'Alter database':'Create database',$m,[],h(DB),false,doc_link(['sql'=>"$vm-database.html",'mariadb'=>(DB!=""?"":"$vm-database"),'pgsql'=>"sql-$vm"."database.html",'cockroach'=>"$vm-database",'mssql'=>"t-sql/statements/$vm-database-transact-sql",'oracle'=>"sqlrf/".strtoupper($vm)."-USER.html",]));$Ib=collations();$B=DB;if($_POST)$B=$J["name"];elseif(DB!="")$J["collation"]=db_collation(DB,$Ib);elseif(JUSH=="sql"){foreach(get_vals("SHOW GRANTS")as$Le){if(preg_match('~ ON (`(([^\\\\`]|``|\\\\.)*)%`\.\*)?~',$Le,$A)&&$A[1]){$B=stripcslashes(idf_unescape("`$A[2]`"));break;}}}echo'
<form method="post">
<p>
',($_POST["add"]||strpos($B,"\n")?"<textarea autofocus name='name' rows='10' cols='40'>\n".h($B).'</textarea><br>':'<input name="name" autofocus value="'.h($B).'" data-maxlength="64" autocapitalize="off">')."\n",($Ib?"<datalist id='collations'>".optionlist(flat_collations())."</datalist>"."<input list='collations' name='collation' value='".h($J["collation"])."' placeholder='(".'collation'.")'>".doc_link(['sql'=>"charset-charsets.html",'mariadb'=>"supported-character-sets-and-collations/",'mssql'=>"relational-databases/system-functions/sys-fn-helpcollations-transact-sql",]):"")."\n",'<input type=\'submit\' value=\'Save\'>
';if(DB!="")echo"<input type='submit' name='drop' value='".'Drop'."'".confirm(sprintf('Drop %s?',DB)).">\n";elseif(!$_POST["add"]&&$_GET["db"]=="")echo
icon("plus","add[0]","+",'Add next')."\n";echo
input_token(),'</form>
';}elseif(isset($_GET["scheme"])){$J=$_POST;$f=(support("comment")&&$_GET["ns"]!=""?schema_comment($_GET["ns"]):"");if($_POST&&!$m){$_=preg_replace('~&ns=[^&]*~','',ME)."ns=";if($_POST["drop"])query_redirect("DROP SCHEMA ".idf_escape($_GET["ns"]),$_,'Schema has been dropped.');else{$B=trim($J["name"]);$_
.=url_escape($B);$Yh=(support("comment")?$J["comment"]:$f);$H=true;$th='Schema has been altered.';if($_GET["ns"]==""){$H=queries("CREATE SCHEMA ".idf_escape($B));$th='Schema has been created.';}elseif($_GET["ns"]!=$B)$H=queries("ALTER SCHEMA ".idf_escape($_GET["ns"])." RENAME TO ".idf_escape($B));elseif($Yh===$f)redirect($_);if($H&&$Yh!==$f)$H=set_schema_comment($B,$Yh);queries_redirect($_,$th,$H);}}$vm=($_GET["ns"]!=""?"alter":"create");page_header($_GET["ns"]!=""?'Alter schema':'Create schema',$m,[],"",false,doc_link(['pgsql'=>"sql-$vm"."schema.html",'cockroach'=>"$vm-schema",'mssql'=>"t-sql/statements/create-schema-transact-sql",]));if(!$J){$J["name"]=$_GET["ns"];$J["comment"]=$f;}echo'
<form method="post">
<p><input name="name" autofocus value="',h($J["name"]),'" autocapitalize="off">
<input type=\'submit\' value=\'Save\'>
';if($_GET["ns"]!="")echo"<input type='submit' name='drop' value='".'Drop'."'".confirm(sprintf('Drop %s?',$_GET["ns"])).">\n";echo(support("comment")?"<p>".'Comment'.": ".adminer()->commentInput('SCHEMA'," name='comment'",$J["comment"])."\n":""),input_token(),'</form>
';}elseif(isset($_GET["call"])){$ba=($_GET["name"]?:$_GET["call"]);$fl=(isset($_GET["callf"])?"FUNCTION":"PROCEDURE");$al=routine($_GET["call"],$fl);$ig=(idx($al["returns"],"type")=="trigger");page_header(($ig?'Triggers':'Call').": ".h($ba),$m,"#routines","",!$al,(isset($_GET["callf"])?"":doc_link(['sql'=>"call.html",'pgsql'=>"sql-call.html",'cockroach'=>"call",'mssql'=>"t-sql/language-elements/execute-transact-sql",])));$Cf=[];$ij=[];foreach($al["fields"]as$s=>$n){if(substr($n["inout"],-3)=="OUT"&&JUSH=='sql')$ij[$s]="@".idf_escape($n["field"])." AS ".idf_escape($n["field"]);if(!$n["inout"]||preg_match('~^(IN|OUTPUT)~',$n["inout"]))$Cf[]=$s;}if(!$m&&$_POST){$ib=[];foreach($al["fields"]as$x=>$n){$X="";if(in_array($x,$Cf)){$X=process_input($n);if($X===false)$X="''";if(isset($ij[$x]))connection()->query("SET @".idf_escape($n["field"])." = $X");}if(isset($ij[$x]))$ib[]="@".idf_escape($n["field"]);elseif(in_array($x,$Cf))$ib[]=$X;}$Da=implode(", ",$ib);$G=(isset($_GET["callf"])||JUSH!="mssql"?(isset($_GET["callf"])?"SELECT ":"CALL ").(idx($al["returns"],"type")=="record"?"* FROM ":"").table($ba)."($Da)":"EXEC ".table($ba).($Da!=""?" $Da":""));$tm=microtime(true);$H=connection()->multi_query($G);$ra=connection()->affected_rows;echo
adminer()->selectQuery($G,$tm,!$H);if(!$H)echo"<p class='error'>".adminer()->error()."\n";else{$h=connect();if($h)$h->select_db(DB);do{$H=connection()->store_result();if(is_object($H))print_select_result($H,$h);else
echo"<p class='message'>".lang_format(['Routine has been called, %d row affected.','Routine has been called, %d rows affected.'],$ra)." <span class='time'>".@date("H:i:s")."</span>\n";}while(connection()->next_result());if($ij)print_select_result(connection()->query("SELECT ".implode(", ",$ij)));}}if($ig){$Jn=driver()->routineTriggers($_GET["call"]);if($Jn){echo"<table>\n";foreach($Jn
as$s=>$J){$t="trigger-$s";$_=preg_replace('~&ns=[^&]*~',"&ns=".url_escape($J["ns"]),ME);echo"<tr><th id='$t'>".h($J["trigger"])."<td><a href='".h($_."table=".url_escape($J["table"])."#triggers")."'>".($J["ns"]!=$_GET["ns"]?"<b>".h($J["ns"])."</b>.":"").h($J["table"])."</a>"."<td class='hover'><a href='".h($_."trigger=".url_escape($J["table"])."&name=".url_escape($J["trigger"]))."'"." id='$t-alter' aria-labelledby='$t-alter $t'>".'Alter'."</a>\n";}echo"</table>\n";}}else{echo'<form method="post">
';if($Cf){echo"<table class='layout'>\n";foreach($Cf
as$x){$n=$al["fields"][$x];$B=$n["field"];echo"<tr><th id='label-field-$x'>".adminer()->fieldName($n);$Y=idx($_POST["fields"],$B);$r=idx($_POST["function"],$B,"");if($Y!=""){if($n["type"]=="set")$Y=implode(",",$Y);}$l=$n["default"];if(!$_POST&&$l!=""){$kb='(:::?[\w ]+)?';if(preg_match("~^N?('(?:[^'\\\\]|'')*')$kb\$~",$l,$A))$Y=idf_unescape($A[1]);elseif(preg_match("~^([-+]?[\\d.]+)$kb\$~",$l,$A))$Y=$A[1];elseif(preg_match("~^NULL$kb\$~i",$l))$r="NULL";else{$Y=$l;$r="SQL";}}input($n,$Y,$r,false,false,"label-field-$x");echo"\n";}echo"</table>\n";}echo'<p>
<input type=\'submit\' value=\'Call\'>
',input_token(),'</form>
';}echo'
',adminer()->commentValue($fl,$al['comment']);}elseif(isset($_GET["foreign"])){$a=$_GET["foreign"];$B=$_GET["name"];$J=$_POST;if($_POST&&!$m&&!$_POST["add"]&&!$_POST["change"]&&!$_POST["change-js"]){if(!$_POST["drop"]){$J["source"]=array_filter($J["source"],'strlen');ksort($J["source"]);$cn=[];foreach($J["source"]as$x=>$X)$cn[$x]=$J["target"][$x];$J["target"]=$cn;}$Wa=false;if(JUSH=="sqlite")$H=recreate_table($a,$a,[],[],[" $B"=>($J["drop"]?"":" ".format_foreign_key($J))]);else{$Yb=$J["constraint"];$b="ALTER TABLE ".table($a);$ed="$b DROP ".(JUSH=="sql"?"FOREIGN KEY ":"CONSTRAINT ").idf_escape($B?:'');if($J["drop"])$H=queries($ed);else{$ka=" ADD".format_foreign_key($J,$Yb);if($B=="")$H=queries($b.$ka);elseif(JUSH=="pgsql"||(JUSH=="sql"&&$Yb!=$B))$H=queries("$ed,$ka");else{$Wa=support("transaction_ddl")&&driver()->begin();$H=($Wa||idx(foreign_keys($a),$B)?queries($ed):true)&&queries($b.$ka)&&(!$Wa||driver()->commit());}}}queries_redirect(ME."table=".url_escape($a),($J["drop"]?'Foreign key has been dropped.':($B!=""?'Foreign key has been altered.':'Foreign key has been created.')),$H);if($Wa)driver()->rollback();if(!$J["drop"])$m='Source and target columns must have the same data type, there must be an index on the target columns and the referenced data must exist.';}$ki=false;if(!$_POST&&$B!=""){$we=foreign_keys($a);$J=idx($we,$B,[]);$ki=!$J;}$Qh=str_replace("{table}",$a,adminer()->namePattern("FOREIGN"));$Th="^".str_replace('\{columns\}','.*',preg_quote($Qh))."$";page_header(($B!=""?'Alter foreign key':'Create foreign key'),$m,["table"=>$a],h($B!=""?$B:$a),$ki,doc_link(['sql'=>"innodb-foreign-key-constraints.html",'mariadb'=>"foreign-keys/",'pgsql'=>"sql-createtable.html#SQL-CREATETABLE-PARMS-REFERENCES",'cockroach'=>"foreign-key",'mssql'=>"t-sql/statements/create-table-transact-sql",'oracle'=>"sqlrf/constraint.html",]));if($_POST){ksort($J["source"]);if($_POST["change"]||$_POST["change-js"])$J["target"]=[];else$J["source"][]="";}elseif($B!=""){$J["source"][]="";$J["constraint"]=$B;}else{$J["table"]=$a;$J["source"]=[""];$J["constraint"]=str_replace("{columns}","",$Qh);}echo'
<form method="post">
';$em=array_keys(fields($a));if($J["db"]!="")connection()->select_db($J["db"]);$dj=null;if($J["ns"]!=""){$dj=get_schema();set_schema($J["ns"]);}$Dk=array_keys(array_filter(table_status('',true),function(array$S){return!$S["dependent"]&&fk_support($S);}));$cn=array_keys(fields(in_array($J["table"],$Dk)?$J["table"]:reset($Dk)));$c=on('change','foreignChange');echo"<p><label>".'Target table'.": ".html_select("table",$Dk,$J["table"],$c)."</label>\n";if(support("scheme")){$li=($J["ns"]!=""?$J["ns"]:$_GET["ns"]);$ml=array_filter(adminer()->schemas(),function($L)use($li){return!driver()->isSystem(DB,$L)||$L==$li||$L==$_GET["ns"];});echo"<label>".'Schema'.": ".html_select("ns",$ml,$li,$c)."</label>";if($dj!==null)set_schema($dj);}elseif(JUSH!="sqlite"){$zl=($J["db"]!=""?$J["db"]:DB);$_c=[];foreach(adminer()->databases()as$k){if(!driver()->isSystem($k)||$k==$zl||$k==DB)$_c[]=$k;}echo"<label>".'DB'.": ".html_select("db",$_c,$zl,$c)."</label>";}if($J["db"]!="")connection()->select_db(DB);echo
input_hidden("change-js"),'<noscript><p><input type=\'submit\' name=\'change\' value=\'Change\'></noscript>
<table',on('change','foreignName',$Th,$Qh),'>
<thead><tr><th id="label-source">Source<th id="label-target">Target<tbody>
';$lg=0;foreach($J["source"]as$x=>$X){echo"<tr>","<td>".html_select("source[".(+$x)."]",[-1=>""]+$em,$X,($lg==count($J["source"])-1?on('change','foreignAddRow'):""),"label-source"),"<td>".html_select("target[".(+$x)."]",$cn,idx($J["target"],$x),"","label-target");$lg++;}echo'</table>
<p>
<label>ON DELETE: ',html_select("on_delete",[-1=>""]+explode("|",driver()->onActions),$J["on_delete"]),'</label>
<label>ON UPDATE: ',html_select("on_update",[-1=>""]+explode("|",driver()->onActions),$J["on_update"]),'</label>
',(support("deferrable")?html_select("deferrable",['NOT DEFERRABLE','DEFERRABLE','DEFERRABLE INITIALLY DEFERRED'],$J["deferrable"]):''),'<p>
<input type=\'submit\' value=\'Save\'>
<noscript><p><input type=\'submit\' name=\'add\' value=\'Add column\'></noscript>
';if($B!="")echo'<input type=\'submit\' name=\'drop\' value=\'Drop\'',confirm(sprintf('Drop %s?',$B)),'>
';if(JUSH!="sqlite"){print_fieldset("options",'Options',$J["constraint"]!=$B&&!preg_match("($Th)",$J["constraint"]));echo"<label>".'Name'.": <input name='constraint' value='".h($J["constraint"])."' autocapitalize='off'></label>\n","</div></fieldset>\n";}echo
input_token(),'</form>
';}elseif(isset($_GET["view"])){$a=$_GET["view"];$J=$_POST;$ej="VIEW";if(JUSH=="pgsql"&&$a!=""){$P=table_status1($a);$ej=strtoupper($P["Engine"]);}if($_POST&&!$m){$B=trim($J["name"]);$Fa=" AS\n$J[select]";$Vg=ME."table=".url_escape($B);$th='View has been altered.';$U=($_POST["materialized"]?"MATERIALIZED VIEW":"VIEW");if(!$_POST["drop"]&&$a==$B&&JUSH!="sqlite"&&$U=="VIEW"&&$ej=="VIEW")query_redirect((JUSH=="mssql"?"ALTER":"CREATE OR REPLACE")." VIEW ".table($B).$Fa,$Vg,$th);else{$gn="adminer_".uniqid();drop_create("DROP $ej ".table($a),"CREATE $U ".table($B).$Fa,"DROP $U ".table($B),"CREATE $U ".table($gn).$Fa,"DROP $U ".table($gn),($_POST["drop"]?substr(ME,0,-1):$Vg),'View has been dropped.',$th,'View has been created.',$a,$B);}}$ki=false;if(!$_POST&&$a!=""){$J=view($a);$ki=!$J["select"];$J["name"]=$a;$J["materialized"]=($ej!="VIEW");if(!$m)$m=adminer()->error();}page_header(($a!=""?'Alter view':'Create view'),$m,["table"=>$a],h($a),$ki,doc_link(['sql'=>"create-view.html",'pgsql'=>"sql-createview.html",'cockroach'=>"create-view",'mssql'=>"t-sql/statements/create-view-transact-sql",'sqlite'=>"lang_createview.html",'oracle'=>"sqlrf/CREATE-VIEW.html",]));echo'
<form method="post">
<p>Name: <input name="name" value="',h($J["name"]),'" data-maxlength="64" autocapitalize="off">
',(support("materializedview")?" ".checkbox("materialized",1,$J["materialized"],'Materialized view'):""),'<p>';textarea("select",$J["select"]);echo'<p>
<input type=\'submit\' value=\'Save\'>
';if($a!="")echo'<input type=\'submit\' name=\'drop\' value=\'Drop\'',confirm(sprintf('Drop %s?',$a)),'>
';echo
input_token(),'</form>
';}elseif(isset($_GET["event"])){$aa=$_GET["event"];$Yf=["YEAR","QUARTER","MONTH","DAY","HOUR","MINUTE","WEEK","SECOND","YEAR_MONTH","DAY_HOUR","DAY_MINUTE","DAY_SECOND","HOUR_MINUTE","HOUR_SECOND","MINUTE_SECOND"];$xm=["ENABLED"=>"ENABLE","DISABLED"=>"DISABLE","SLAVESIDE_DISABLED"=>"DISABLE ON SLAVE"];$J=$_POST;if($_POST&&!$m){if($_POST["drop"])query_redirect("DROP EVENT ".idf_escape($aa),substr(ME,0,-1),'Event has been dropped.');elseif(in_array($J["INTERVAL_FIELD"],$Yf)&&isset($xm[$J["STATUS"]])){$kl="\nON SCHEDULE ".($J["INTERVAL_VALUE"]?"EVERY ".q($J["INTERVAL_VALUE"])." $J[INTERVAL_FIELD]".($J["STARTS"]?" STARTS ".q($J["STARTS"]):"").($J["ENDS"]?" ENDS ".q($J["ENDS"]):""):"AT ".q($J["STARTS"]))." ON COMPLETION".($J["ON_COMPLETION"]?"":" NOT")." PRESERVE";queries_redirect(substr(ME,0,-1),($aa!=""?'Event has been altered.':'Event has been created.'),queries(($aa!=""?"ALTER EVENT ".idf_escape($aa).$kl.($aa!=$J["EVENT_NAME"]?"\nRENAME TO ".idf_escape($J["EVENT_NAME"]):""):"CREATE EVENT ".idf_escape($J["EVENT_NAME"]).$kl)."\n".$xm[$J["STATUS"]]." COMMENT ".q($J["EVENT_COMMENT"]).rtrim(" DO\n$J[EVENT_DEFINITION]",";").";"));}}$ki=false;if(!$J&&$aa!=""){$K=get_rows("SELECT * FROM information_schema.EVENTS WHERE EVENT_SCHEMA = ".q(DB)." AND EVENT_NAME = ".q($aa));$ki=!$K;$J=reset($K);}page_header(($aa!=""?'Alter event'.": ".h($aa):'Create event'),$m,"#events","",$ki,doc_link(['sql'=>"create-event.html"]));echo'
<form method="post">
<table class="layout">
<tr><th>Name<td><input name="EVENT_NAME" value="',h($J["EVENT_NAME"]),'" data-maxlength="64" autocapitalize="off">
<tr><th title="datetime">Start<td><input name="STARTS" value="',h("$J[EXECUTE_AT]$J[STARTS]"),'">
<tr><th title="datetime">End<td><input name="ENDS" value="',h($J["ENDS"]),'">
<tr><th>Every
<td><input type="number" name="INTERVAL_VALUE" value="',h($J["INTERVAL_VALUE"]),'" class="size"> ',html_select("INTERVAL_FIELD",$Yf,$J["INTERVAL_FIELD"]),'<tr><th>Status<td>',html_select("STATUS",$xm,$J["STATUS"]),'<tr><th>Comment<td><input name="EVENT_COMMENT" value="',h($J["EVENT_COMMENT"]),'" data-maxlength="64">
<tr><th><td>',checkbox("ON_COMPLETION","PRESERVE",$J["ON_COMPLETION"]=="PRESERVE",'On completion preserve'),'</table>
<p>';textarea("EVENT_DEFINITION",$J["EVENT_DEFINITION"]);echo'<p>
<input type=\'submit\' value=\'Save\'>
';if($aa!="")echo'<input type=\'submit\' name=\'drop\' value=\'Drop\'',confirm(sprintf('Drop %s?',$aa)),'>
';echo
input_token(),'</form>
';}elseif(isset($_GET["procedure"])){$ba=($_GET["name"]?:$_GET["procedure"]);$al=(isset($_GET["function"])?"FUNCTION":"PROCEDURE");$J=$_POST;$J["fields"]=(array)$J["fields"];if($_POST&&!process_fields($J["fields"])&&!$m){foreach($J["fields"]as$x=>$n){if($n["field"]=="")unset($J["fields"][$x]);}$Ci=routine($_GET["procedure"],$al);$Ai=($Ci?routine_id($ba,$Ci):"");$ai=routine_id($J["name"],$J);$i=create_routine($al,$J);$Vg=substr(ME,0,-1);$th='Routine has been altered.';$o=$J["fields"];ksort($o);$o=array_values($o);$Mk=false;if(JUSH=="pgsql"&&$Ci){foreach($Ci["fields"]as$s=>$n){if($n["default"]!=""&&$o[$s]["default"]==""){$Mk=true;break;}}}if(!$_POST["drop"]&&$Ai==$ai&&!$Mk&&connection()->flavor!="mysql")queries_redirect($Vg,$th,queries(substr_replace($i,(JUSH=="mssql"?' OR ALTER':' OR REPLACE'),6,0)));else{$gn="adminer_".uniqid();drop_create("DROP $al $Ai",$i,"DROP $al $ai",create_routine($al,["name"=>$gn]+$J),"DROP $al ".routine_id($gn,$J),$Vg,'Routine has been dropped.',$th,'Routine has been created.',$ba,$J["name"]);}}$ki=false;if(!$_POST&&$ba!=""){$J=routine($_GET["procedure"],$al);$ki=!$J;$J["name"]=$ba;}$dl=strtolower($al);page_header(($ba!=""?(isset($_GET["function"])?'Alter function':'Alter procedure').": ".h($ba):(isset($_GET["function"])?'Create function':'Create procedure')),$m,"#routines","",$ki,doc_link(['sql'=>"create-procedure.html",'mariadb'=>"create-$dl/",'pgsql'=>"sql-create$dl.html",'cockroach'=>"create-$dl",'mssql'=>"t-sql/statements/create-$dl-transact-sql",]));if(!$_POST&&$ba=="")$J["language"]="sql";$Ib=(JUSH=="sql"?flat_collations():[]);$bl=routine_languages();echo($Ib?"<datalist id='collations'>".optionlist($Ib)."</datalist>":""),'
<form method="post" id="form">
<p>Name: <input name="name" value="',h($J["name"]),'" data-maxlength="64" autocapitalize="off">
',($bl?"<label>".'Language'.": ".html_select("language",array_keys($bl),$J["language"],on('change','routineLanguage',$bl))."</label>\n":""),'<input type=\'submit\' value=\'Save\'>
<div class="scrollable">
<table id="edit-fields" class="nowrap">
';edit_fields($J["fields"],$Ib,$al);if(isset($_GET["function"])){echo"<tr><td>".'Return type';edit_type("returns",(array)$J["returns"],$Ib,[],(JUSH=="pgsql"?["void","trigger"]:[]));}echo'</table>
',script("editFields();"),'</div>
<p>';textarea("definition",$J["definition"],20,80,($bl[$J["language"]]?:JUSH));echo'<p>
<input type=\'submit\' value=\'Save\'>
';if($ba!="")echo'<input type=\'submit\' name=\'drop\' value=\'Drop\'',confirm(sprintf('Drop %s?',$ba)),'>
';$el=routine_options($al);if($el){$Si=false;foreach($el
as$x=>$xo){$l=($xo?reset($xo):"");$J["options"][$x]=idx($J["options"],$x,$l);if($J["options"][$x]!=$l)$Si=true;}print_fieldset("options",'Options',$Si);echo"<table class='layout'>\n";foreach($el
as$x=>$xo){$wg="label-option-$x";$pn=str_replace("_"," ",$x);$M=[];foreach($xo
as$Y)$M[$Y]=(strpos($Y,"$pn ")===0?substr($Y,strlen($pn)+1):$Y);echo"<tr><th id='$wg'>$pn<td>".($M?html_select("options[$x]",$M,$J["options"][$x],"",$wg):"<input name='options[$x]' value='".h($J["options"][$x])."' aria-labelledby='$wg' autocapitalize='off'>")."\n";}echo"</table>\n</div></fieldset>\n";}echo
input_token(),'</form>
';}elseif(isset($_GET["sequence"])){$da=$_GET["sequence"];$J=$_POST;if($_POST&&!$m){$_=substr(ME,0,-1);$B=trim($J["name"]);if($_POST["drop"])query_redirect("DROP SEQUENCE ".idf_escape($da),$_,'Sequence has been dropped.');elseif($da=="")query_redirect("CREATE SEQUENCE ".idf_escape($B),$_,'Sequence has been created.');elseif($da!=$B)query_redirect("ALTER SEQUENCE ".idf_escape($da)." RENAME TO ".idf_escape($B),$_,'Sequence has been altered.');else
redirect($_);}$ki=(!$_POST&&$da!=""&&!get_val("SELECT relname FROM pg_class WHERE relkind = 'S' AND relnamespace = ".driver()->nsOid." AND relname = ".q($da)));page_header(($da!=""?'Alter sequence'.": ".h($da):'Create sequence'),$m,"#sequences","",$ki,doc_link(['pgsql'=>"sql-createsequence.html",'cockroach'=>"create-sequence",]));if(!$J)$J["name"]=$da;echo'
<form method="post">
<p><input name="name" value="',h($J["name"]),'" autocapitalize="off">
<input type=\'submit\' value=\'Save\'>
';if($da!="")echo"<input type='submit' name='drop' value='".'Drop'."'".confirm(sprintf('Drop %s?',$da)).">\n";echo
input_token(),'</form>
';}elseif(isset($_GET["type"])){function
enum_values($Gc){$Y="'(?:[^']|'')*'";if(!preg_match('~^AS\s+ENUM\s*\(\s*('.$Y.'(?:\s*,\s*'.$Y.')*)\s*\)$~i',$Gc,$A))return
null;preg_match_all('~'.$Y.'~',$A[1],$bh);return$bh[0];}function
add_enum_values($U,$zi,$Xh){$Ei=enum_values($zi);$fi=enum_values($Xh);if($Ei===null||$fi===null)return
null;$I=[];$s=0;foreach($fi
as$Y){if($Y===idx($Ei,$s))$s++;else$I[]="ALTER TYPE ".idf_escape($U)." ADD VALUE $Y".($s<count($Ei)?" BEFORE ".$Ei[$s]:"");}return($s==count($Ei)?$I:null);}$ea=$_GET["type"];$J=$_POST;$Nn=($ea!=""?array_search($ea,types(true)):0);$U=($Nn?type_definition(+$Nn):[]);$qi=($U["kind"]=='d'?"DOMAIN":"TYPE");if($_POST&&!$m){$_=substr(ME,0,-1);$B=trim($J["name"]);$Fa=trim(str_replace("\r","",$J["as"]));$ci=(preg_match('~^AS\s+(?!ENUM\b|RANGE\b|\()~i',$Fa)?"DOMAIN":"TYPE");$th='Type has been altered.';$b=(!$_POST["drop"]&&$ea!=""&&$ci==$qi?($Fa==$U["definition"]?[]:add_enum_values($ea,$U["definition"],$Fa)):null);if($b!==null){if($ea!=$B)$b[]="ALTER $qi ".idf_escape($ea)." RENAME TO ".idf_escape($B);if(!$b)redirect($_);$Xd=false;foreach($b
as$G){if(!queries($G)){$Xd=true;break;}}queries_redirect($_,$th,!$Xd);}else{$gn="adminer_".uniqid();drop_create("DROP $qi ".idf_escape($ea),"CREATE $ci ".idf_escape($B)." $Fa","DROP $ci ".idf_escape($B),"CREATE $ci ".idf_escape($gn)." $Fa","DROP $ci ".idf_escape($gn),$_,'Type has been dropped.',$th,'Type has been created.',$ea,$B);}}page_header(($ea!=""?'Alter type'.": ".h($ea):'Create type'),$m,"#user-types","",($Nn===false),doc_link(['pgsql'=>"sql-createtype.html",'cockroach'=>"create-type",]));if(!$J){$J["name"]=$ea;$J["as"]=($ea!=""?$U["definition"]:"AS ");}echo'
<form method="post">
<p>
','Name'.": <input name='name' value='".h($J['name'])."' autocapitalize='off'>\n";textarea("as",$J["as"]);echo"<p><input type='submit' value='".'Save'."'>\n";if($ea!="")echo"<input type='submit' name='drop' value='".'Drop'."'".confirm(sprintf('Drop %s?',$ea)).">\n";echo
input_token(),'</form>
';}elseif(isset($_GET["check"])){$a=$_GET["check"];$B="$_GET[name]";$J=$_POST;if($J&&!$m){$Vg=ME."table=".url_escape($a);$wh='Check has been dropped.';$uh='Check has been altered.';$vh='Check has been created.';if(JUSH=="sqlite"&&!(min_version(3.53)&&($B==""||idx(driver()->checkConstraints($a),$B)!=$B))){$ka=($J["drop"]?"":($J["name"]!=""?"CONSTRAINT ".idf_escape($J["name"])." ":"")."CHECK ($J[clause])");queries_redirect($Vg,($J["drop"]?$wh:($B!=""?$uh:$vh)),recreate_table($a,$a,[],[],[],"",[],"$B",$ka));}else{$b="ALTER TABLE ".table($a);$sb=" CHECK ($J[clause])";$gn="adminer_".uniqid();drop_create("$b DROP CONSTRAINT ".idf_escape($B),"$b ADD".($J["name"]!=""?" CONSTRAINT ".idf_escape($J["name"]):"").$sb,"$b DROP CONSTRAINT ".idf_escape($J["name"]),"$b ADD CONSTRAINT ".idf_escape($gn).$sb,"$b DROP CONSTRAINT ".idf_escape($gn),$Vg,$wh,$uh,$vh,$B,$J["name"]);}}$ki=false;if(!$J){$wb=driver()->checkConstraints($a);$ki=($B!=""&&!$wb[$B]);$J=["name"=>($B==""?object_name("CHECK",$a,[]):($wb[$B]!=$B?$B:"")),"clause"=>$wb[$B]];}page_header(($B!=""?'Alter check':'Create check'),$m,["table"=>$a],h($B!=""?$B:$a),$ki,doc_link(['sql'=>"create-table-check-constraints.html",'mariadb'=>"constraint/",'pgsql'=>"ddl-constraints.html#DDL-CONSTRAINTS-CHECK-CONSTRAINTS",'cockroach'=>"check",'mssql'=>"relational-databases/tables/create-check-constraints",'sqlite'=>"lang_createtable.html#check_constraints",]));echo'
<form method="post">
<p><label>Name: <input name="name" value="',h($J["name"]),'" data-maxlength="64" autocapitalize="off"></label>
<p>';textarea("clause",$J["clause"]);echo'<p><input type=\'submit\' value=\'Save\'>
';if($B!="")echo'<input type=\'submit\' name=\'drop\' value=\'Drop\'',confirm(sprintf('Drop %s?',$B)),'>
';echo
input_token(),'</form>
';}elseif(isset($_GET["trigger"])){$a=$_GET["trigger"];$B="$_GET[name]";$In=trigger_options();$J=trigger($B,$a);$ki=($B!=""&&!$J);$Qh=str_replace("{table}",$a,adminer()->namePattern("TRIGGER"));$J+=["Trigger"=>strtr($Qh,["{timing}"=>"b","{event}"=>"i","{columns}"=>"","{type}"=>"row"])];if($_POST){if(!$m&&in_array($_POST["Timing"],$In["Timing"])&&in_array($_POST["Event"],$In["Event"])&&in_array($_POST["Type"],$In["Type"])){$Fi=" ON ".table($a);$ed="DROP TRIGGER ".idf_escape($B).(JUSH=="pgsql"?$Fi:"");$Vg=ME."table=".url_escape($a);if($_POST["drop"])query_redirect($ed,$Vg,'Trigger has been dropped.');else{if($B!="")queries($ed);queries_redirect($Vg,($B!=""?'Trigger has been altered.':'Trigger has been created.'),queries(create_trigger($Fi,$_POST)));if($B!="")queries(create_trigger($Fi,$J+["Type"=>reset($In["Type"])]));}}$J=$_POST;}page_header(($B!=""?'Alter trigger':'Create trigger'),$m,["table"=>$a],h($B!=""?$B:$a),$ki,doc_link(['sql'=>"create-trigger.html",'pgsql'=>"sql-createtrigger.html",'cockroach'=>"create-trigger",'mssql'=>"t-sql/statements/create-trigger-transact-sql",'sqlite'=>"lang_createtrigger.html",'oracle'=>"lnpls/CREATE-TRIGGER-statement.html",]));$Th=strtr(preg_quote($Qh),['\{timing\}'=>'[abi]','\{event\}'=>'[iud]*','\{columns\}'=>'.*','\{type\}'=>'(row|statement)']);$Gn=on('change','triggerChange',"^$Th$",$Qh);$ti=on('input','triggerChange',"^$Th$",$Qh);echo'
<form method="post" id="form">
<table class="layout">
<tr><th>Time
<td>',html_select("Timing",$In["Timing"],$J["Timing"],$Gn),'<tr><th>Event<td>',html_select("Event",$In["Event"],$J["Event"],$Gn),(in_array("UPDATE OF",$In["Event"])?" <input name='Of' value='".h($J["Of"])."' class='hidden'$ti>":""),'<tr><th>Type<td>',html_select("Type",$In["Type"],$J["Type"],$Gn),'<tr><th>Name<td><input name="Trigger" value="',h($J["Trigger"]),'" data-maxlength="64" autocapitalize="off">
</table>
',script("fire(qs('#form')['Timing'], 'change');"),'<p>';textarea("Statement",$J["Statement"]);echo'<p>
<input type=\'submit\' value=\'Save\'>
';if($B!="")echo'<input type=\'submit\' name=\'drop\' value=\'Drop\'',confirm(sprintf('Drop %s?',$B)),'>
';echo
input_token(),'</form>
';}elseif(isset($_GET["user"])){function
grant($Le,array$kk,$e,$Fi){if(!$kk)return
true;if($kk==["ALL PRIVILEGES","GRANT OPTION"])return($Le=="GRANT"?queries("$Le ALL PRIVILEGES$Fi WITH GRANT OPTION"):queries("$Le ALL PRIVILEGES$Fi")&&queries("$Le GRANT OPTION$Fi"));return
queries("$Le ".preg_replace('~(GRANT OPTION)\([^)]*\)~','\1',implode("$e, ",$kk).$e).$Fi);}function
queries_password($xe,$oo,$Ej){remember_query(sprintf($xe,$oo,"<password>"));return
connection()->query(sprintf($xe,$oo,q($Ej)));}$fa=$_GET["user"];$kk=[""=>["All privileges"=>""]];foreach(get_rows("SHOW PRIVILEGES")as$J){foreach(explode(",",($J["Privilege"]=="Grant option"?"":$J["Context"]))as$dc)$kk[$dc=="File access on server"?"Server Admin":$dc][$J["Privilege"]]=$J["Comment"];}unset($kk["Server Admin"]["Usage"]);foreach($kk["Tables"]as$x=>$X)unset($kk["Databases"][$x]);$Zh=[];if($_POST){foreach($_POST["objects"]as$x=>$X)$Zh[$X]=(array)$Zh[$X]+idx($_POST["grants"],$x,[]);}$Me=[];$H=(isset($_GET["host"])?connection()->query("SHOW GRANTS FOR ".q($fa)."@".q($_GET["host"])):null);$ki=(isset($_GET["host"])&&!$H);if($H){while($J=$H->fetch_row()){if(preg_match('~GRANT (.*) ON (.*) TO ~',$J[0],$A)&&preg_match_all('~ *([^(,]*[^ ,(])( *\([^)]+\))?~',$A[1],$bh,PREG_SET_ORDER)){foreach($bh
as$X){if($X[1]!="USAGE")$Me["$A[2]$X[2]"][$X[1]]=true;if(preg_match('~ WITH GRANT OPTION~',$J[0]))$Me["$A[2]$X[2]"]["GRANT OPTION"]=true;}}}}if($_POST&&!$m){$Di=(isset($_GET["host"])?q($fa)."@".q($_GET["host"]):"''");if($_POST["drop"])query_redirect("DROP USER $Di",ME."privileges=",'User has been dropped.');else{$ei=q($_POST["user"])."@".q($_POST["host"]);$Ej=$_POST["pass"];$lc=false;$H=true;if($Di!=$ei){$lc=queries_password("CREATE USER %s IDENTIFIED BY ".($_POST["hashed"]?"PASSWORD %s":"%s"),$ei,$Ej);$H=$lc;}elseif($Ej!="")$H=queries_password("SET PASSWORD FOR %s = ".(min_version(8,99)||$_POST["hashed"]?"%s":"PASSWORD(%s)"),$ei,$Ej);if($H){$Wk=[];foreach($Zh
as$qi=>$Le){if(isset($_GET["grant"]))$Le=array_filter($Le);$Le=array_keys($Le);if(isset($_GET["grant"]))$Wk=array_diff(array_keys(array_filter($Zh[$qi],'strlen')),$Le);elseif($Di==$ei){$_i=array_keys((array)$Me[$qi]);$Wk=array_diff($_i,$Le);$Le=array_diff($Le,$_i);unset($Me[$qi]);}if(preg_match('~^(.+)\s*(\(.*\))?$~U',$qi,$A)&&(!grant("REVOKE",$Wk,$A[2]," ON $A[1] FROM $ei")||!grant("GRANT",$Le,$A[2]," ON $A[1] TO $ei"))){$H=false;break;}}}if($H&&isset($_GET["host"])){if($Di!=$ei)queries("DROP USER $Di");elseif(!isset($_GET["grant"])){foreach($Me
as$qi=>$Wk){if(preg_match('~^(.+)(\(.*\))?$~U',$qi,$A))grant("REVOKE",array_keys($Wk),$A[2]," ON $A[1] FROM $ei");}}}if($H&&!Queries::$queries)redirect(ME."privileges=");queries_redirect(ME."privileges=",(isset($_GET["host"])?'User has been altered.':'User has been created.'),$H);if($lc)connection()->query("DROP USER $ei");}}page_header((isset($_GET["host"])?'Username'.": ".h("$fa@$_GET[host]"):'Create user'),$m,["privileges"=>['','Privileges']],"",$ki,doc_link(['sql'=>"grant.html",'mariadb'=>"grant"]));$J=$_POST;if($J)$Me=$Zh;else{$J=$_GET+["host"=>get_val("SELECT SUBSTRING_INDEX(CURRENT_USER, '@', -1)")];$Me[(DB==""||$Me?"":idf_escape(addcslashes(DB,"%_\\"))).".*"]=[];}echo'<form method="post">
<table class="layout">
<tr><th>Server<td><input name="host" data-maxlength="60" value="',h($J["host"]),'" autocapitalize="off">
<tr><th>Username<td><input name="user" data-maxlength="80" value="',h($J["user"]),'" autocapitalize="off">
<tr><th>Password<td><input name="pass" id="pass" value="',h($J["pass"]),'" autocomplete="new-password">
',($J["hashed"]?"":script("typePassword(qs('#pass'));")),(min_version(8,99)?"":checkbox("hashed",1,$J["hashed"],'Hashed',on('click','hashedClick'))),'</table>

',"<table class='odds'>\n","<thead><tr><th colspan='2'>".'Privileges';$s=0;foreach($Me
as$qi=>$Le){echo'<th>'.($qi!="*.*"?"<input name='objects[$s]' value='".h($qi)."' size='10' autocapitalize='off'>":input_hidden("objects[$s]","*.*")."*.*");$s++;}echo"<tbody>\n";foreach([""=>"","Server Admin"=>'Server',"Databases"=>'Database',"Tables"=>'Table',"Procedures"=>'Routine',]as$dc=>$Kc){foreach((array)$kk[$dc]as$jk=>$f){echo"<tr><td".($Kc?">$Kc<td":" colspan='2'").' lang="en" title="'.h($f).'">'.h($jk);$s=0;foreach($Me
as$qi=>$Le){$B="'grants[$s][".h(strtoupper($jk))."]'";$Y=$Le[strtoupper($jk)];if($dc=="Server Admin"&&$qi!=(isset($Me["*.*"])?"*.*":".*"))echo"<td>";elseif(isset($_GET["grant"]))echo"<td><select name=$B><option><option value='1'".($Y?" selected":"").">".'Grant'."<option value='0'".($Y=="0"?" selected":"").">".'Revoke'."</select>";else
echo"<td align='center'><label class='block'>","<input type='checkbox' name=$B value='1'".($Y?" checked":"").($jk=="All privileges"?" id='grants-$s-all'":($jk=="Grant option"?"":on('click','grantsClick',"grants-$s-all"))).">","</label>";$s++;}}}echo"</table>\n",'<p>
<input type=\'submit\' value=\'Save\'>
';if(isset($_GET["host"]))echo'<input type=\'submit\' name=\'drop\' value=\'Drop\'',confirm(sprintf('Drop %s?',"$fa@$_GET[host]")),'>
';echo
input_token(),'</form>
';}elseif(isset($_GET["processlist"])){if(support("kill")){if($_POST&&!$m){$tg=0;foreach((array)$_POST["kill"]as$X){if(adminer()->killProcess($X))$tg++;}queries_redirect(ME."processlist=",lang_format(['%d process has been killed.','%d processes have been killed.'],$tg),$tg||!$_POST["kill"]);}}page_header('Process list',$m);echo'
<form method="post">
<div class="scrollable">
<table class="nowrap checkable odds"',on('click','tableClick').on('dblclick','tableClick'),'>
';$s=-1;foreach(adminer()->processList()as$s=>$J){if(!$s){echo"<thead><tr lang='en'>".(support("kill")?"<td class='hover'>":"");foreach($J
as$x=>$X)echo"<th>$x".doc_link(['sql'=>"show-processlist.html#processlist_".strtolower($x),'pgsql'=>"monitoring-stats.html#PG-STAT-ACTIVITY-VIEW",'oracle'=>"refrn/V-SESSION.html",]);echo"<tbody>\n";}$vf=(JUSH=="sql"?"Id":"pid");echo"<tr>".(support("kill")?"<td class='hover'>".checkbox("kill[]",$J[$vf],0,"","","","process-$s"):"");foreach($J
as$x=>$X)echo"<td".($x==$vf?" id='process-$s'":"").">".($X!=""&&((JUSH=="sql"&&$x=="Info"&&preg_match("~Query|Killed~",$J["Command"]))||(JUSH=="pgsql"&&$x=="query")||(JUSH=="oracle"&&$x=="sql_text"))?"<code class='sql jush-".JUSH."' data-full='".h($X)."'>".shorten_utf8($X,100,"</code>").' <a href="'.h(($J["db"]!=""?preg_replace('~&db=[^&]*~','',ME)."db=".url_escape($J["db"])."&":ME)."sql=".url_escape($X)).'">'.'Clone'.'</a>'.' '.copy_icon():h($X));echo"\n";}echo'</table>
</div>
<p>
',script("copyCode(qsl('table'));");if(support("kill"))echo
format_number($s+1)."/".sprintf('%d in total',max_connections()),"<p><input type='submit' value='".'Kill'."'>\n";echo
input_token(),'</form>
',script("tableCheck();");}elseif($_GET["select"]!=""){$a=$_GET["select"];$S=table_status1($a);$w=indexes($a);$o=fields($a);$we=column_foreign_keys($a);$yi=$S["Oid"];$Yk=[];$e=[];$ql=[];$Ui=[];$kn=null;foreach($o
as$x=>$n){$B=adminer()->fieldName($n);$Sh=html_entity_decode(strip_tags($B),ENT_QUOTES);if(isset($n["privileges"]["select"])&&$B!=""){$e[$x]=$Sh;if(is_shortable($n))$kn=adminer()->selectLengthProcess();}if(isset($n["privileges"]["where"])&&$B!="")$ql[$x]=$Sh;if(isset($n["privileges"]["order"])&&$B!="")$Ui[$x]=$Sh;$Yk+=$n["privileges"];}list($M,$Oe)=adminer()->selectColumnsProcess($e,$w);$M=array_unique($M);$Oe=array_unique($Oe);$fg=count($Oe)<count($M);$Z=adminer()->selectSearchProcess($o,$w,$S);$C=adminer()->selectOrderProcess($o,$w);if($fg){$C=array_values(array_filter($C,function($X)use($M){return
in_array(preg_replace('~ DESC( NULLS LAST)?$~','',$X),$M);}));}$z=adminer()->selectLimitProcess();if($_GET["val"]&&is_ajax()){header("Content-Type: text/plain; charset=utf-8");foreach($_GET["val"]as$Wn=>$J){$Fb=bracket_escape(key($J),true);$Fa=convert_field($o[$Fb]);$M=[$Fa?:idf_escape($Fb)];$Z[]=where_check(bracket_escape($Wn,true),$o);$I=driver()->select($a,$M,$Z,$M);if($I)echo
first($I->fetch_row());}exit;}$fk=$Zn=[];foreach($w
as$v){if($v["type"]=="PRIMARY"){$fk=array_flip($v["columns"]);$Zn=($M?$fk:[]);foreach($Zn
as$x=>$X){if(in_array(idf_escape($x),$M))unset($Zn[$x]);}break;}}if($yi&&!$fk){$fk=$Zn=[$yi=>0];$w[]=["type"=>"PRIMARY","columns"=>[$yi]];}if($_POST&&!$m){$Io=$Z;if(!$_POST["all"]&&is_array($_POST["check"])){$wb=[];foreach($_POST["check"]as$sb)$wb[]=where_check($sb,$o);$Io[]="((".implode(") OR (",$wb)."))";}$Ko=$Io;$Io=($Io?"\nWHERE ".implode(" AND ",$Io):"");if($_POST["export"]){save_settings(["output"=>$_POST["output"],"format"=>$_POST["format"]],"adminer_import");dump_headers($a);adminer()->dumpTable($a,"");$xl=($M?:["*"]);$gc=convert_fields($e,$o,$M);if($gc)$xl[]=substr($gc,2);$G="";if(is_array($_POST["check"])&&!$fk){$Ce=implode(", ",$xl)."\nFROM ".table($a);$Qe=($Oe&&$fg?"\nGROUP BY ".implode(", ",$Oe):"").($C?"\nORDER BY ".implode(", ",$C):"");$Tn=[];foreach($_POST["check"]as$X)$Tn[]="(SELECT".limit($Ce,"\nWHERE ".($Z?implode(" AND ",$Z)." AND ":"").where_check($X,$o).$Qe,1).")";$G=implode(" UNION ALL ",$Tn);}adminer()->dumpData($a,"table",$G,$xl,$Ko,($fg?$Oe:[]),$C);adminer()->dumpFooter();exit;}if(!adminer()->selectEmailProcess($Z,$we)){if($_POST["save"]||$_POST["delete"]){$H=true;$ra=0;$Wa=false;$O=[];if(!$_POST["delete"]){foreach($o
as$B=>$X){$u=bracket_escape($B);if(isset($_POST["fields"][$u])||$_FILES["fields-$u"]){$X=process_input($o[$B]);if($X!==null&&($_POST["clone"]||$X!==false))$O[idf_escape($B)]=($X!==false?$X:idf_escape($B));}}}if($_POST["delete"]||$O){$G=($_POST["clone"]?"INTO ".table($a)." (".implode(", ",array_keys($O)).")\nSELECT ".implode(", ",$O)."\nFROM ".table($a):"");if($_POST["all"]||($fk&&is_array($_POST["check"]))||$fg){$H=($_POST["delete"]?driver()->delete($a,$Io):($_POST["clone"]?queries("INSERT $G$Io".driver()->insertReturning($a)):driver()->update($a,$O,$Io)));$ra=connection()->affected_rows;if(is_object($H))$ra+=$H->num_rows;}else{$Wa=count((array)$_POST["check"])>1&&driver()->begin();foreach((array)$_POST["check"]as$X){$Ho="\nWHERE ".($Z?implode(" AND ",$Z)." AND ":"").where_check($X,$o);$H=($_POST["delete"]?driver()->delete($a,$Ho,1):($_POST["clone"]?queries("INSERT".limit1($a,$G,$Ho)):driver()->update($a,$O,$Ho,1)));if(!$H)break;$ra+=connection()->affected_rows;}if($Wa&&$H&&!driver()->commit())$H=false;}}$th=lang_format(['%d item has been affected.','%d items have been affected.'],$ra);if($_POST["clone"]&&$H&&$ra==1){$Fg=last_id($H);if($Fg)$th=sprintf('Item%s has been inserted.'," $Fg");}queries_redirect(remove_from_uri($_POST["all"]&&$_POST["delete"]?"page|next":""),$th,$H);if($Wa)driver()->rollback();if(!$_POST["delete"]){$Vj=(array)$_POST["fields"];edit_form($a,array_intersect_key($o,$Vj),$Vj,!$_POST["clone"],$m);page_footer();exit;}}elseif(!$_POST["import"]){$H=true;$ra=0;$Wa=count((array)$_POST["val"])>1&&driver()->begin();foreach((array)$_POST["val"]as$Wn=>$J){$O=[];foreach($J
as$x=>$X){$x=bracket_escape($x,true);$O[idf_escape($x)]=(preg_match('~char|text|string~',$o[$x]["type"])||$X!=""?adminer()->processInput($o[$x],$X):"NULL");}$H=driver()->update($a,$O," WHERE ".($Z?implode(" AND ",$Z)." AND ":"").where_check(bracket_escape($Wn,true),$o),($fg||$fk?0:1)," ");if(!$H)break;$ra+=connection()->affected_rows;}if($Wa)$H=$H&&driver()->commit();queries_redirect(remove_from_uri(),lang_format(['%d item has been affected.','%d items have been affected.'],$ra),$H);if($Wa)driver()->rollback();}else{save_settings(["format"=>$_POST["separator"]],"adminer_import");$ge=get_file("csv_file",true);if(!is_string($ge))$m=upload_error($ge);elseif(!preg_match('~~u',$ge))$m='File must be in UTF-8 encoding.';else{$Jb=array_keys($o);$Cl=($_POST["separator"]=="csv"?",":($_POST["separator"]=="tsv"?"\t":";"));$pc=parse_csv($ge,$Cl);$ra=count($pc);driver()->begin();$K=[];foreach($pc
as$x=>$xo){if(!$x&&(driver()->primary!=""||!array_diff($xo,$Jb))){$Jb=$xo;$ra--;}else{$O=[];foreach($xo
as$s=>$Fb){$n=idx($o,$Jb[$s],["null"=>true]);$O[idf_escape($Jb[$s])]=($Fb==""&&$n["null"]?"NULL":q(csv_value($Fb)));}$K[]=$O;}}$H=(!$K||driver()->insertUpdate($a,$K,$fk));if($H)driver()->commit();queries_redirect(remove_from_uri("page|next"),lang_format(['%d row has been imported.','%d rows have been imported.'],$ra),$H);driver()->rollback();}}}}$Qm=adminer()->tableName($S);if(is_ajax()){page_headers();ob_start();}else
page_header('Select'.": $Qm",$m,[],"",(!$o&&support("table")),($o?doc_link([JUSH=>driver()->tableHelp($a,is_view($S))]):""));$O=null;if(isset($Yk["insert"])||!support("table")){$O="";foreach((array)$_GET["where"]as$X){$Y=$X["val"];if(is_array($Y))$Y=(count($Y)==1&&preg_match('~^val-(.*)~s',reset($Y),$A)?$A[1]:"");if($X["col"]!=""&&$Y!=""&&($X["op"]=="="||(!$X["op"]&&(is_array($X["val"])||!preg_match('~[_%]~',$Y)))))$O
.="&set[".url_escape(bracket_escape($X["col"]))."]=".url_escape($Y);}}adminer()->selectLinks($S,$O);if(!$e&&support("table"))echo"<p class='error'>".'Unable to select the table.'."\n";else{echo"<form id='form'>\n","<div hidden>";hidden_fields_get();echo(DB!=""?input_hidden("db",DB).(isset($_GET["ns"])?input_hidden("ns",$_GET["ns"]):""):""),input_hidden("select",$a),"</div>\n";adminer()->selectColumnsPrint($M,$e);adminer()->selectSearchPrint($Z,$ql,$w,$S);adminer()->selectOrderPrint($C,$Ui,$w);adminer()->selectLimitPrint($z);if($kn!==null)adminer()->selectLengthPrint($kn);adminer()->selectActionPrint($w);$jm=[];foreach((array)$_GET["where"]as$X){if($X["op"]=="SQL")$jm[]=$X["val"];}$om=($jm&&$_SERVER["HTTP_SEC_FETCH_SITE"]!="same-origin"?hash_hmac('sha256',json_encode([$a,$jm]),$_SESSION["token"]):"");echo($om?input_hidden("sql_sig",$om):""),"</form>\n";if($om&&$_GET["sql_sig"]!==$om){echo"<p class='error'>".'Invalid CSRF token. Submit the form again.'.' '.'If you did not send this request from Adminer, close this page.'."\n";page_footer();exit;}$D=$_GET["page"];$ze=null;if($D=="last"){$ze=get_val(count_rows($a,$Z,$fg,$Oe));$D=floor(max(0,intval($ze)-1)/$z);}$wl=$M;$Pe=$Oe;if(!$wl){$wl[]="*";$gc=convert_fields($e,$o,$M);if($gc)$wl[]=substr($gc,2);}foreach($M
as$x=>$X){$n=$o[idf_unescape($X)];if($n&&($Fa=convert_field($n)))$wl[$x]="$Fa AS $X";}if(JUSH=="pgsql"||JUSH=="mssql"){foreach((array)$_GET["columns"]as$x=>$X){if(isset($wl[$x])&&$X["fun"])$wl[$x].=" AS ".idf_escape(apply_sql_function($X["fun"],($X["col"]!=""?$X["col"]:"*")));}}if(!$fg&&$Zn){foreach($Zn
as$x=>$X){$wl[]=idf_escape($x);if($Pe)$Pe[]=idf_escape($x);}}$H=driver()->select($a,$wl,$Z,$Pe,$C,$z,$D,true);if(!is_object($H))echo"<p class='error'>".(adminer()->error()?:'Unknown error.')."\n";else{$td=[];$K=[];while($J=$H->fetch_assoc()){if($D&&JUSH=="oracle")unset($J["RNUM"]);$K[]=$J;}$cf=($z&&(support("cursor")?$_GET["next"]!="":count($K)>=$z));if(is_ajax()&&$cf)header("X-Next-Page: ".pagination_href($D+1));if($_GET["modify"]&&$K){$kh=max_input_vars(count($K[0])+1,20);echo($kh&&count($K)>$kh?"<p class='error'>".max_input_vars_error()."\n":"");}echo"<form method='post' enctype='multipart/form-data'".on_upload_progress($fo).">\n";if($_GET["page"]!="last"&&$z&&$Oe&&$fg&&JUSH=="sql")$ze=get_val(" SELECT FOUND_ROWS()");if(!$K)echo"<p class='message'>".'No rows.'."\n";else{$Sa=adminer()->backwardKeys($a,$Qm);$Tk=[];reset($M);foreach($K[0]as$x=>$X){if(!isset($Zn[$x])){$X=idx($_GET["columns"],key($M))?:[];$Tk[$x]=["fun"=>$X["fun"],"col"=>($M?$X["col"]:$x)];next($M);}}echo"<div class='scrollable'>","<table id='table' class='nowrap checkable odds'".on('click','tableClick').on('dblclick','tableClick').on('keydown','editingKeydown').">\n","<thead><tr>".(!$Oe&&$M?"":"<td class='hover check sticky'><input type='checkbox' id='all-page' class='jsonly' title='".'All rows on this page'."'".on('click','formCheck','^check').">");$Uh=[];$Ak=1;foreach($Tk
as$x=>$X){$n=$o[$X["col"]];$B=($n?adminer()->fieldName($n,$Ak):($X["fun"]?($X["col"]!=""?h($X["col"]):"*"):h($x)));if($B!=""){$Ak++;$Uh[$x]=$B;$d=idf_escape($x);$sf=remove_from_uri('(order|desc)[^=]*|page|next').'&order[0]='.url_escape($x);$Kc="&desc[0]=1";$bm=preg_replace('~ DESC( NULLS LAST)?$~','',$C[0]);$dm=($bm==$d||$bm==$x);echo"<th id='th[".h(bracket_escape($x))."]'".($dm?" aria-sort='".($bm==$C[0]?"ascending":"descending")."'":"").">";$He=apply_sql_function(h($X["fun"]),$B);$cm=isset($n["privileges"]["order"])||$X["fun"];echo($cm?"<a href='".h($sf.($dm&&$bm==$C[0]?$Kc:''))."'>$He</a>":$He),doc_link([JUSH=>idx($n,"doc")]);$sh=($cm?"<a href='".h($sf.$Kc)."' title='".'descending'."' class='text'> ↓</a>":'');if(!$X["fun"]&&isset($n["privileges"]["where"]))$sh
.="<a href='#fieldset-search' title='".'Search'."' class='text jsonly'".on('click','selectSearch',$x)."> =</a>";echo($sh?"<span class='column'>$sh</span>":"");}}$Mg=[];if($_GET["modify"]){foreach($K
as$J){foreach($J
as$x=>$X)$Mg[$x]=max($Mg[$x],min(40,utf8_length((string)$X)));}}$nf=[];$mf=[];foreach((array)$_GET["where"]as$X){$X+=["col"=>"","op"=>"","val"=>""];$Fb=$X["col"];$pl=$X["val"];if(!is_array($pl)&&($pl!=""||preg_match('~NULL$~',$X["op"]))&&(!$X["op"]||in_array($X["op"],adminer()->operators($S)))){$Og=strtr(preg_quote($pl),["%"=>".*?","_"=>"."]);$Kj=["LIKE %%"=>$Og,"ILIKE %%"=>$Og,"REGEXP"=>$pl]+(JUSH=="pgsql"?["~"=>$pl,"~*"=>$pl]:[])+($Fb!=""?[]:["="=>'^'.preg_quote($pl).'\z',"IN"=>'^(?:'.implode("|",array_map('preg_quote',array_map('trim',explode(",",$pl)))).')\z',"LIKE"=>"^$Og\\z","ILIKE"=>"^$Og\\z","FIND_IN_SET"=>'(?<=^|,)'.preg_quote($pl).'(?=,|\z)',]);foreach(($Fb!=""?[$Fb=>$o[$Fb]]:$o)as$B=>$n){if($Fb!=""||is_searchable($n,$X)){$Ji=$X["op"]?:(!preg_match('~'.text_type().'~',$n["type"])?"IN":(preg_match('~%~',$pl)?"LIKE":"LIKE %%"));if(isset($Kj[$Ji])){$zb=preg_match('~^ILIKE|\*$~',$Ji)||($Ji!="~"&&preg_match('~^(sql|mssql|sqlite)$~',JUSH));$nf[$B][]="(?".($zb?"i":"").":$Kj[$Ji])";}elseif($Ji=="IS NULL"&&$Fb=="")$mf[$B]=true;}}}}echo($Sa?"<th>".'Relations':"")."<tbody>\n";$jn=h(remove_from_uri("text_length")."&text_length=");if(is_ajax())ob_end_clean();foreach(adminer()->rowDescriptions($K,$we)as$Oh=>$J){$Vn=unique_array($K[$Oh],$w);$af=($Vn||$fg);if(!$Vn){$Vn=[];foreach($K[$Oh]as$x=>$X){if(!in_array(idx(idx($Tk,$x,[]),"fun"),driver()->grouping))$Vn[$x]=$X;}}$Wn="";$s=0;foreach($Vn
as$x=>$X){$Sk=idx($Tk,$x,[]);if($M&&$Sk&&!isset($o[$Sk["col"]]))continue;$He=idx($Sk,"fun","");$Fb=($He?$Sk["col"]:$x);$n=(array)$o[$Fb];$eg=is_blob($n);if(!$He&&strlen($X)>64&&driver()->md5(idf_escape($Fb),$n)){$He="md5";$X=md5($eg?(string)driver()->value($X,$n):$X);}if($He){$Wn
.="&fun[$s]=".url_escape($He)."&col[$s]=".url_escape($Fb).($X!==null?"&val[$s]=".url_escape($X===false?"f":$X):"");$s++;}else$Wn
.="&".($X!==null?"where[".url_escape(bracket_escape($Fb))."]=".url_escape($X===false?"f":$X):"null[]=".url_escape($Fb));}$u=bracket_escape($Wn);$xg=function($x)use($u){$t="val[$u][".bracket_escape($x)."]";return(preg_match('~\s~',$t)?"":h($t));};$yg=array_filter(array_map($xg,($af?array_keys(array_intersect_key($Vn,$Uh)):[])));if(!$yg&&$Uh)$yg=array_filter([$xg(key($Uh))]);$yg=implode(" ",$yg);echo"<tr>".(!$Oe&&$M?"":"<td class='hover check sticky'>".($fg||information_schema(DB)?"":"<a href='".h(ME."edit=".url_escape($a).$Wn)."' class='edit'".($yg?" id='edit-$Oh' aria-labelledby='edit-$Oh $yg'":"").">".'edit'."</a> ").checkbox("check[]",substr($Wn,1),in_array(substr($Wn,1),(array)$_POST["check"]),"","","",$yg));foreach($J
as$x=>$X){if(isset($Uh[$x])){$He=$Tk[$x]["fun"];$Fb=$Tk[$x]["col"];$n=(array)$o[$x];if($X!=""&&(!isset($td[$x])||$td[$x]!=""))$td[$x]=(is_mail($X)?$Uh[$x]:"");$_="";if(is_blob($n)&&$X!="")$_=ME.'download='.url_escape($a).'&field='.url_escape($x).$Wn;if(!$_&&$X!==null){foreach((array)$we[$x]as$q){if(count($we[$x])==1||end($q["source"])==$x){$_="";foreach($q["source"]as$s=>$em)$_
.=where_link($s,$q["target"][$s],$K[$Oh][$em]);$_=($q["db"]!=""?preg_replace('~&db=[^&]*~',"&db=".url_escape($q["db"]),ME):ME).'select='.url_escape($q["table"]).$_;if($q["ns"]!="")$_=preg_replace('~&ns=[^&]*~',"&ns=".url_escape($q["ns"]),$_);if(count($q["source"])==1)break;}}}if($He=="count"&&$Fb==""){$_=ME."select=".url_escape($a);$s=0;foreach((array)$_GET["where"]as$W){if(!array_key_exists($W["col"],$Vn))$_
.=where_link($s++,$W["col"],$W["val"],$W["op"]);}foreach($Vn
as$pg=>$W){if(idx(idx($Tk,$pg,[]),"fun")){$_="";break;}$_
.=where_link($s++,$pg,$W);}}$tf=select_value($X,$_,$n,$kn,($He?[]:idx($nf,$x,[])));if($X===null&&!$He&&isset($mf[$x]))$tf="<mark>$tf</mark>";$u=bracket_escape($Wn);$t=h("val[$u][".bracket_escape($x)."]");$Xj=idx(idx($_POST["val"],$u),bracket_escape($x));$co=idx($n["privileges"],"update")&&!is_identity_always($n);$od=$K[$Oh][$x];$pd=!is_array($J[$x])&&!is_blob($n)&&is_utf8($od)&&!$He&&!$n["generated"]&&$co;$U=($He=="min"||$He=="max"?$o[$Fb]["type"]:$n["type"]);$in=preg_match('~text|json|lob~',$U);$gg=preg_match(number_type(),$U)||preg_match('~^(avg|ceil|char_length|count|count distinct|floor|len|length|round|sum|time_to_sec)$~',$He);echo"<td id='$t'".($gg&&($X===null||is_numeric(strip_tags($tf))||$U=="money")?" class='number'":"");if(($_GET["modify"]&&$pd&&$od!==null)||$Xj!==null){$We=h($Xj!==null?$Xj:$od);echo">".($in?"<textarea name='$t' cols='30' rows='".(substr_count($od,"\n")+1)."'>\n$We</textarea>":"<input name='$t' value='$We' size='$Mg[$x]'>");}else{$Xg=(strpos($tf,"<i>…</i>")!==false);if($Xg&&!$He&&$n&&$X===$od)$tf=preg_replace('~<i>…</i>((</\w+>)*)$~',"\\1<a href='".addcslashes($jn,'\\$')."'".on('click','selectLoadText').">…</a>",$tf);$nd=adminer()->editVal($od,$n);echo($co?" data-text='".($Xg?2:($in?1:0))."'".($pd?"":" data-warning='".'Use the edit link to modify this value.'."'").($pd&&!$Xg&&html_entity_decode(strip_tags($tf),ENT_QUOTES,"UTF-8")!==$nd?" data-value='".h($nd)."'":""):"").">$tf";}}}if($Sa)echo"<td>";adminer()->backwardKeysPrint($Sa,$K[$Oh]);echo"</tr>\n";}if(is_ajax())exit;echo"</table>\n","</div>\n";}if(!is_ajax()){$qa=get_settings("adminer_import");if($K||$D||$cf){$Ld=true;if($_GET["page"]!="last"){if(!$z||(count($K)<$z&&($K||!$D)))$ze=($D?$D*$z:0)+count($K);elseif(JUSH!="sql"||!$fg){$ze=($fg?null:found_rows($S,$Z));$Ld=!driver()->hasEstimatedRows();if($ze===null||(!$Ld&&$ze<max(1e4,2*($D+1)*$z))){$ze=first(slow_query(count_rows($a,$Z,$fg,$Oe)));$Ld=true;}}}if(!support("cursor"))$cf=(($ze===false?count($K)+1:$ze-$D*$z)>$z);$oj=($z&&($cf||$D));if($oj)echo($cf?'<p><a href="'.h(pagination_href($D+1)).'" class="loadmore"'.on('click','selectLoadMore','Loading…').'>'.'Load more data'.'</a>':''),"\n";echo"<div class='footer'><div>\n";if($oj){$ih=($ze===false?$D+($K?(count($K)>=$z?2:1):0):floor(($ze-1)/$z));echo"<fieldset><legend>".'Page'."</legend>";if(!support("cursor")){echo
pagination(0,$D).($D>5?" …":"");for($s=max(1,$D-4);$s<min($ih,$D+5);$s++)echo
pagination($s,$D);if($ih>0)echo($D+5<$ih?" …":""),($Ld&&$ze!==false?pagination($ih,$D):" <a href='".h(remove_from_uri("page")."&page=last")."' title='~$ih'>".'last'."</a>");}else
echo
pagination(0,$D).($D>1?" …":""),($D?pagination($D,$D):""),($cf?pagination($D+1,$D)." …":"");echo"</fieldset>\n";}echo"<fieldset>","<legend>".'Whole result'."</legend>";$Sc=($Ld?"":"~ ").$ze;$wg=($ze!==false?($Ld?"":"~ ").lang_format(['%d row','%d rows'],$ze):"");echo
checkbox("all",1,0,$wg,on('click','countRows',$Sc))."\n","</fieldset>\n";if(adminer()->selectCommandPrint())echo'<fieldset',($_GET["modify"]?'':" title='".'Ctrl+click on a value to modify it.'."'"),'>
<legend><a href=\'',h($_GET["modify"]?remove_from_uri("modify"):relative_uri()."&modify=1"),'\'>Modify</a></legend><div>
<input type=\'submit\' id=\'save\' value=\'Save\'',($_GET["modify"]||$_POST["val"]?'':" class='jsonly' disabled"),'>
</div></fieldset>

<fieldset><legend>Selected <span id="selected"></span></legend><div>
<input type=\'submit\' name=\'edit\' value=\'Edit\'>
',(support("sql")?"<input type='submit' name='clone' value='".'Clone'."'>\n":""),'<input type=\'submit\' name=\'delete\' value=\'Delete\'',confirm(),'>
</div></fieldset>
';$xe=adminer()->dumpFormat();foreach((array)$_GET["columns"]as$d){if($d["fun"]||($d["col"]!=""&&!isset($o[$d["col"]]))){unset($xe['sql']);break;}}if($xe){print_fieldset("export",'Export'." <span id='selected2'></span>");$jj=adminer()->dumpOutput();echo($jj?html_select("output",$jj,$qa["output"])." ":""),html_select("format",$xe,$qa["format"])," <input type='submit' name='export' value='".'Export'."'>\n","</div></fieldset>\n";}adminer()->selectEmailPrint(array_filter($td,'strlen'),$e);echo"</div></div>\n";}if(adminer()->selectImportPrint())echo"<p>","<a href='#import' class='toggle'>".'Import'."</a>","<span id='import'".($_POST["import"]?"":" class='hidden'").">: ",($fo?input_hidden(ini_get("session.upload_progress.name"),$fo):""),file_input(" name='csv_file'"," ".html_select("separator",["csv"=>"CSV,","csv;"=>"CSV;","tsv"=>"TSV"],$qa["format"])." <input type='submit' name='import' value='".'Import'."'>".($fo?" <progress class='jsonly hidden' max='1' value='0'></progress>":"")),"</span>";echo
input_token(),"</form>\n",(!$Oe&&$M?"":script("tableCheck();"));}}}if(is_ajax()){ob_end_clean();exit;}}elseif(isset($_GET["variables"])){$P=isset($_GET["status"]);page_header($P?'Status':'Variables');$yo=($P?adminer()->showStatus():adminer()->showVariables());if(!$yo)echo"<p class='message'>".'No rows.'."\n";else{echo"<table>\n";foreach($yo
as$J){echo"<tr>";$x=array_shift($J);echo"<th><code class='jush-".JUSH.($P?"status":"set")."'>".h($x)."</code>";foreach($J
as$X)echo"<td>".nl_br(h($X));}echo"</table>\n";}}elseif(isset($_GET["script"])){header("Content-Type: application/json; charset=utf-8");if($_GET["script"]=="db"){$Em=["Data_length"=>0,"Index_length"=>0,"Data_free"=>0];foreach(table_status()as$B=>$S){json_row("Comment-$B",h($S["Comment"]).($S["Error"]?" <span class='error'>".h($S["Error"])."</span>":""));if(!is_view($S)||preg_match('~materialized~i',$S["Engine"])){foreach(["Engine","Collation"]as$x)json_row("$x-$B",h($S[$x]));foreach(array_keys($Em+["Auto_increment"=>0,"Rows"=>0])as$x){if(array_key_exists($x,$S))json_row("$x-$B",format_status($S,$x));if($S[$x]!=""&&isset($Em[$x]))$Em[$x]+=($S["Engine"]!="InnoDB"||$x!="Data_free"?$S[$x]:0);}}}if(function_exists('Adminer\db_status'))$Em=db_status();foreach($Em
as$x=>$X)json_row("sum-$x",adminer()->formatSizeValue($X));json_row("");}else{foreach(count_tables(adminer()->databases(false))as$k=>$X){json_row("tables-$k",format_number($X));json_row("size-$k",db_size($k));}json_row("");}exit;}else{if(!isset($_GET["select"])&&support("single_table")){$T=tables_list();if($T)redirect(ME.(support("table")?"table=":"select=").url_escape(key($T)));}$ph=ME.(isset($_GET["select"])?"select=&":"");$an=array_merge((array)$_POST["tables"],(array)$_POST["views"]);if($an&&!$m&&!$_POST["search"]){$H=true;$th="";if(JUSH=="sql"&&$_POST["tables"]&&count($_POST["tables"])>1&&($_POST["drop"]||$_POST["truncate"]||$_POST["copy"]))queries("SET foreign_key_checks = 0");if($_POST["truncate"]){if($_POST["tables"])$H=truncate_tables($_POST["tables"]);$th='Tables have been truncated.';}elseif($_POST["move"]){$H=move_tables((array)$_POST["tables"],(array)$_POST["views"],$_POST["target"]);$th='Tables have been moved.';}elseif($_POST["copy"]){$H=copy_tables((array)$_POST["tables"],(array)$_POST["views"],$_POST["target"]);$th='Tables have been copied.';}elseif($_POST["drop"]){if($_POST["views"])$H=drop_views($_POST["views"]);if($H&&$_POST["tables"])$H=drop_tables($_POST["tables"]);$th='Tables have been dropped.';}elseif(JUSH=="sqlite"&&$_POST["check"]){foreach((array)$_POST["tables"]as$R){foreach(get_rows("PRAGMA integrity_check(".q($R).")")as$J)$th
.="<b>".h($R)."</b>: ".h($J["integrity_check"])."<br>";}}elseif(JUSH=="mssql"&&$_POST["check"]){foreach((array)$_POST["tables"]as$R){foreach(get_rows("DBCC CHECKTABLE (".q(table($R)).") WITH TABLERESULTS")as$J)$th
.="<b>".h($R)."</b>: ".h($J["MessageText"])."<br>";}}elseif(JUSH!="sql"){$H=(JUSH=="sqlite"?queries("VACUUM"):apply_queries("VACUUM".($_POST["optimize"]?" ANALYZE":""),(array)$_POST["tables"]));$th='Tables have been optimized.';}elseif(!$_POST["tables"])$th='No tables.';elseif($H=queries(($_POST["optimize"]?"OPTIMIZE":($_POST["check"]?"CHECK":($_POST["repair"]?"REPAIR":"ANALYZE")))." TABLE ".implode(", ",array_map('Adminer\idf_escape',$_POST["tables"])))){while($J=$H->fetch_assoc())$th
.="<b>".h($J["Table"])."</b>: ".h($J["Msg_text"])."<br>";}queries_redirect(relative_uri(),$th,$H);}page_header(($_GET["ns"]==""?'Database'.": ".h(DB):'Schema'.": ".h($_GET["ns"])),$m,true);if(adminer()->homepage()){if($_GET["ns"]!==""){if(support("scheme")&&support("comment")){$f=schema_comment($_GET["ns"]);if($f!="")echo"<p class='nowrap'>".'Comment'.": ".adminer()->commentValue('SCHEMA',$f)."\n";}$C=$_GET["order"];$Ee=($C||support("fast_status"));echo"<div>\n","<h3 id='tables-views'>".'Tables and views'."</h3>\n";$Zm=($Ee?table_status():tables_list());$ke=$_GET["filter"];if($ke!=""){foreach($Zm
as$R=>$P){if(stripos("$R",$ke)===false)unset($Zm[$R]);}}if(!$Zm)echo"<p class='message'>".'No tables.'."\n";else{echo"<form method='post'>\n";if(support("table")){echo"<fieldset><legend>".'Search data in tables'." <span id='selected2'></span></legend><div>";$Ji=idx($_POST,"op",JUSH=="elastic"?"should":"LIKE %%");echo
html_select("op",adminer()->operators(),$Ji);$G=($_POST?$_POST["query"]:$_GET["query"]);echo" <input type='search' name='query' value='".h($G!=""?$G:$ke)."'".on('keydown','submitKeydown','search').">"," <input type='submit' name='search' value='".'Search'."'>\n","</div></fieldset>\n";if(!$m&&(!$_POST||$_POST["search"])&&$G!="")search_tables($G,$Ji);}echo"<div class='scrollable'>\n","<table class='nowrap checkable odds'".on('click','tableClick').on('dblclick','tableClick').">\n",'<thead><tr>','<td class="hover"><input id="check-all" type="checkbox" class="jsonly" title="'.'All'.'"'.on('click','formCheck','^(tables|views)\[').'>','<th class="sticky"'.(!$C&&!preg_match('~^(sqlite|mongo)$~',JUSH)?" aria-sort='ascending'":'').'><a href="'.h(substr($ph,0,-1)).'">'.'Table'.'</a>';$e=["Engine"=>['Engine'.doc_link(['sql'=>'storage-engines.html'])]];$Ib=collations();if($Ib)$e["Collation"]=['Collation'.doc_link(['sql'=>'charset-charsets.html','mariadb'=>'supported-character-sets-and-collations/'])];if(function_exists('Adminer\alter_table'))$e["Data_length"]=['Data Length'.doc_link(['sql'=>'show-table-status.html','pgsql'=>'functions-admin.html#FUNCTIONS-ADMIN-DBOBJECT','oracle'=>'refrn/ALL_TABLES.html']),"create",'Alter table',];if(support("indexes"))$e["Index_length"]=['Index Length'.doc_link(['sql'=>'show-table-status.html','pgsql'=>'functions-admin.html#FUNCTIONS-ADMIN-DBOBJECT']),"indexes",'Alter indexes',];$e["Data_free"]=['Data Free'.doc_link(['sql'=>'show-table-status.html']),"edit",'New item'];if(function_exists('Adminer\alter_table'))$e["Auto_increment"]=['Auto Increment'.doc_link(['sql'=>'example-auto-increment.html','mariadb'=>'auto_increment/']),"auto_increment=1&create",'Alter table',];$e["Rows"]=['Rows'.doc_link(['sql'=>'show-table-status.html','pgsql'=>'catalog-pg-class.html#CATALOG-PG-CLASS','oracle'=>'refrn/ALL_TABLES.html']),"select",'Select data',];if(support("comment"))$e["Comment"]=['Comment'.doc_link(['sql'=>'show-table-status.html','pgsql'=>'functions-info.html#FUNCTIONS-INFO-COMMENT-TABLE','cockroach'=>'comment-on']),];$Ga=['Engine','Collation','Comment'];foreach($e
as$x=>$d)echo"<th".($C==$x?" aria-sort='".(in_array($x,$Ga)?"ascending":"descending")."'":"")."><a href='".h($ph)."order=$x'>$d[0]</a>";echo"<tbody>\n";if($C){uasort($Zm,function($ha,$Pa)use($C,$Ga){$I=($ha[$C]<$Pa[$C]?-1:($ha[$C]>$Pa[$C]?1:0));return(in_array($C,$Ga)?$I:-$I);});}$T=0;$Em=["Data_length"=>0,"Index_length"=>0,"Data_free"=>0];$s=0;foreach($Zm
as$B=>$P){$Ao=($Ee?is_view($P):$P!==null&&!preg_match('~table|sequence~i',$P));$P=($Ee?$P:['Engine'=>$P]);$t="table-".($s++);echo'<tr><td class="hover">'.checkbox(($Ao?"views[]":"tables[]"),$B,in_array("$B",$an,true),"","","",$t),'<th class="sticky">'.(support("table")||support("indexes")?"<a href='".h(ME)."table=".url_escape($B)."' title='".'Show structure'."' id='$t'>".h($B).'</a>':h($B));if($Ao&&!preg_match('~materialized~i',$P['Engine'])){$pn='View';echo'<td colspan="'.(count($e)-(support("comment")?2:1)).'">'.(support("view")?"<a href='".h(ME)."view=".url_escape($B)."' title='".'Alter view'."'>$pn</a>":$pn),"<td align='right'><a href='".h(ME)."select=".url_escape($B)."' title='".'Select data'."'>?</a>";if(support("comment"))echo'<td>'.h($P['Comment']);}else{if($Ee){foreach(array_keys($Em)as$x)$Em[$x]+=($P["Engine"]!="InnoDB"||$x!="Data_free"?idx($P,$x):0);}foreach($e
as$x=>$d){$t=" id='$x-".h($B)."'";echo($d[1]?"<td align='right'>".($x=="Index_length"&&$P["invalid_index"]?"<span class='error'>INVALID</span> ":"")."<a href='".h(ME."$d[1]=").url_escape($B)."'$t title='$d[2]'>".format_status($P,$x)."</a>":"<td$t>".h(idx($P,$x,'?')).($x=="Comment"&&$P["Error"]?" <span class='error'>".h($P["Error"])."</span>":""));}$T++;}echo"\n";}echo"<tr><td class='hover'><th class='sticky'>".sprintf('%d in total',count($Zm)),"<td>".h(JUSH=="sql"?get_val("SELECT @@default_storage_engine"):""),($Ib?"<td>".h(db_collation(DB,$Ib)):'');if($Ee&&function_exists('Adminer\db_status'))$Em=db_status();foreach($Em
as$x=>$Dm)echo($e[$x]?"<td align='right' id='sum-$x'>".($Ee?adminer()->formatSizeValue($Dm):""):"");echo"\n","</table>\n",($Ee?'':script("ajaxSetHtml('".js_escape(ME)."script=db');")),"</div>\n";if(!information_schema(DB)){$to="<input type='submit' value='".'Vacuum'."'".on_help("VACUUM")."> ";$Oi="<input type='submit' name='optimize' value='".'Optimize'."'".on_help(JUSH=="sql"?"OPTIMIZE TABLE":"VACUUM ANALYZE")."> ";$hk=(JUSH=="sqlite"?$to."<input type='submit' name='check' value='".'Check'."'".on_help("PRAGMA integrity_check")."> ":(JUSH=="pgsql"?$to.$Oi:(JUSH=="mssql"?"<input type='submit' name='check' value='".'Check'."'".on_help("DBCC CHECKTABLE")."> ":(JUSH=="sql"?"<input type='submit' value='".'Analyze'."'".on_help("ANALYZE TABLE")."> ".$Oi."<input type='submit' name='check' value='".'Check'."'".on_help("CHECK TABLE")."> "."<input type='submit' name='repair' value='".'Repair'."'".on_help("REPAIR TABLE")."> ":"")))).(function_exists('Adminer\truncate_tables')?"<input type='submit' name='truncate' value='".'Truncate'."'".confirm().on_help(JUSH=="sqlite"?"DELETE":"TRUNCATE".(JUSH=="pgsql"?"":" TABLE"))."> ":"").(function_exists('Adminer\drop_tables')?"<input type='submit' name='drop' value='".'Drop'."'".confirm().on_help("DROP TABLE").">":"");echo($hk?"<div class='footer'><div>\n<fieldset><legend>".'Selected'." <span id='selected'></span></legend><div>$hk\n</div></fieldset>\n":"");$j=(support("scheme")?adminer()->schemas():adminer()->databases());if(count($j)!=1&&function_exists('Adminer\move_tables')){echo"<fieldset><legend>".'Move to another database'." <span id='selected3'></span></legend><div>";$k=(isset($_POST["target"])?$_POST["target"]:(support("scheme")?$_GET["ns"]:DB));echo($j?html_select("target",$j,$k):'<input name="target" value="'.h($k).'" autocapitalize="off">'),"</label> <input type='submit' name='move' value='".'Move'."'>",(support("copy")?" <input type='submit' name='copy' value='".'Copy'."'> ".checkbox("overwrite",1,$_POST["overwrite"],'overwrite'):""),"</div></fieldset>\n";}echo"<input type='hidden' name='all' value=''".on('click','countTables',$T).">\n",input_token(),"</div></div>\n";}echo"</form>\n",script("tableCheck();");}echo(function_exists('Adminer\alter_table')?"<p class='links hover'><a href='".h(ME)."create='>".'Create table'."</a>\n":''),(support("view")?"<a href='".h(ME)."view='>".'Create view'."</a>\n":""),"</div>\n";if(support("routine")){echo"<div>\n","<h3 id='routines'>".'Routines'."</h3>\n";$gl=routines();if($gl){echo"<table class='odds'>\n",'<thead><tr><th>'.'Name'.'<th>'.'Type'.'<th>'.'Return type'."<td class='hover'><tbody>\n";foreach($gl
as$s=>$J){$t="routine-$s";$B=($J["SPECIFIC_NAME"]==$J["ROUTINE_NAME"]?"":"&name=".url_escape($J["ROUTINE_NAME"]));echo'<tr>',"<th id='$t'><a href=\"".h(ME.($J["ROUTINE_TYPE"]!="PROCEDURE"?'callf=':'call=').url_escape($J["SPECIFIC_NAME"]).$B).'"'.' title="'.($J["DTD_IDENTIFIER"]=="trigger"?'Triggers':'Call').'">'.h($J["ROUTINE_NAME"]).'</a>','<td>'.h($J["ROUTINE_TYPE"]),'<td>'.h($J["DTD_IDENTIFIER"]),'<td class="hover"><a href="'.h(ME.($J["ROUTINE_TYPE"]!="PROCEDURE"?'function=':'procedure=').url_escape($J["SPECIFIC_NAME"]).$B).'"'." id='$t-alter' aria-labelledby='$t-alter $t'>".'Alter'."</a>";}echo"</table>\n";}echo'<p class="links hover">'.(support("procedure")?'<a href="'.h(ME).'procedure=">'.'Create procedure'.'</a>':'').'<a href="'.h(ME).'function=">'.'Create function'."</a>\n","</div>\n";}if(support("sequence")){echo"<div>\n","<h3 id='sequences'>".'Sequences'."</h3>\n";$Gl=get_vals("SELECT relname FROM pg_class WHERE relkind = 'S' AND relnamespace = ".driver()->nsOid." ORDER BY relname");if($Gl){echo"<table class='odds'>\n","<thead><tr><th>".'Name'."<tbody>\n";foreach($Gl
as$X)echo"<tr><th><a href='".h(ME)."sequence=".url_escape($X)."'>".h($X)."</a>\n";echo"</table>\n";}echo"<p class='links hover'><a href='".h(ME)."sequence='>".'Create sequence'."</a>\n","</div>\n";}if(support("type")){echo"<div>\n","<h3 id='user-types'>".'User types'."</h3>\n";$qo=types();if($qo){echo"<table class='odds'>\n","<thead><tr><th>".'Name'."<tbody>\n";foreach($qo
as$X)echo"<tr><th><a href='".h(ME)."type=".url_escape($X)."'>".h($X)."</a>\n";echo"</table>\n";}echo"<p class='links hover'><a href='".h(ME)."type='>".'Create type'."</a>\n","</div>\n";}if(support("event")){echo"<div>\n","<h3 id='events'>".'Events'."</h3>\n";$K=get_rows("SHOW EVENTS");if($K){echo"<table>\n","<thead><tr><th>".'Name'."<th>".'Schedule'."<th>".'Start'."<th>".'End'."<td class='hover'><tbody>\n";foreach($K
as$s=>$J){$t="event-$s";echo"<tr>","<th id='$t'>".h($J["Name"]),"<td>".($J["Execute at"]?'At given time'."<td>".h($J["Execute at"]):'Every'." ".h($J["Interval value"])." ".h($J["Interval field"])."<td>".h($J["Starts"])),"<td>".h($J["Ends"]),'<td class="hover"><a href="'.h(ME).'event='.url_escape($J["Name"])."\" id='$t-alter' aria-labelledby='$t-alter $t'>".'Alter'.'</a>';}echo"</table>\n";$Id=get_val("SELECT @@event_scheduler");if($Id&&$Id!="ON")echo"<p class='error'><code class='jush-sqlset'>event_scheduler</code>: ".h($Id)."\n";}echo'<p class="links hover"><a href="'.h(ME).'event=">'.'Create event'."</a>\n","</div>\n";}}elseif(support("extension")){$Ud=get_rows("SELECT e.extname, e.extversion, n.nspname, obj_description(e.oid, 'pg_extension') AS comment
FROM pg_extension e
JOIN pg_namespace n ON n.oid = e.extnamespace
ORDER BY e.extname");if($Ud){echo"<div>\n","<h3 id='extensions'>".'Extensions'."</h3>\n","<table class='odds'>\n","<thead><tr><th>".'Name'."<th>".'Version'."<th>".'Schema'."<th>".'Comment'."<tbody>\n";foreach($Ud
as$J)echo"<tr><th><code class='jush-pgsqlext'>".h($J["extname"])."</code>","<td>".h($J["extversion"]),"<td><a href='".h(substr(ME,0,-1).url_escape($J["nspname"]))."'>".h($J["nspname"])."</a>","<td>".h($J["comment"]),"\n";echo"</table>\n","</div>\n";}}}}page_footer();