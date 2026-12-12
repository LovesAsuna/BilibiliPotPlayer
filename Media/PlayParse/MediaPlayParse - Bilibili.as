/*
	Bilibili media parse
	author: chen310
	link: https://github.com/chen310/BilibiliPotPlayer
*/

// void OnInitialize()
// void OnFinalize()
// string GetTitle() 									-> get title for UI
// string GetVersion									-> get version for manage
// string GetDesc()										-> get detail information
// string GetLoginTitle()								-> get title for login dialog
// string GetLoginDesc()								-> get desc for login dialog
// string GetUserText()									-> get user text for login dialog
// string GetPasswordText()								-> get password text for login dialog
// string ServerCheck(string User, string Pass) 		-> server check
// string ServerLogin(string User, string Pass) 		-> login
// void ServerLogout() 									-> logout
//------------------------------------------------------------------------------------------------
// bool PlayitemCheck(const string &in)					-> check playitem
// array<dictionary> PlayitemParse(const string &in)	-> parse playitem
// bool PlaylistCheck(const string &in)					-> check playlist
// array<dictionary> PlaylistParse(const string &in)	-> parse playlist

const string BILIBILI_USER_AGENT = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_12_5) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/59.0.3071.115 Safari/537.36";

Config ConfigData;
uint lastCookieCheck = 0;
uint cookieCheckInterval = 0;
string cookieRefreshNote;

void OnInitialize() {
	HostSetUrlHeaderHTTP("bilivideo.com", "Referer: https://www.bilibili.com\r\n");
	HostSetUrlHeaderHTTP("bilivideo.cn", "Referer: https://www.bilibili.com\r\n");
	HostSetUrlHeaderHTTP("bilibili.com", "Referer: https://www.bilibili.com\r\n");
}

string host = "https://api.bilibili.com";
string mixin_key;

string GetTitle() {
	return "Bilibili";
}

string GetVersion() {
	return "1.3";
}

string GetDesc() {
	return "https://www.bilibili.com";
}

string GetLoginTitle()
{
	return "请输入配置文件所在位置";
}

string GetLoginDesc()
{
	return "请输入配置文件所在位置";
}

string GetUserText()
{
	return "配置文件路径";
}

string GetPasswordText()
{
	return "";
}

string ServerCheck(string User, string Pass) {
	if (User.empty()) {
		return "未填写配置文件路径";
	}
	if (!isFileExists(User)) {
		return "配置文件不存在";
	}
	if (ConfigData.cookie.empty()) {
		return "未填写cookie";
	}
	string info = "";
	JsonReader reader;
	JsonValue root;
	string res = post("https://api.bilibili.com/x/web-interface/nav");
	if (reader.parse(res, root) && root.isObject()) {
		if (root["code"].asInt() != 0) {
			return cookieRefreshNote.empty() ? "无法获取用户信息" : cookieRefreshNote;
		}
		JsonValue data = root["data"];
		if (data.isObject()) {
			info += "用户名: " + data["uname"].asString() + "\n";
			info += "uid: " + data["mid"].asInt() + "\n";
			info += "等级: " + data["level_info"]["current_level"].asString() + "\n";
			info += "硬币: " + data["money"].asFloat() + "\n";
		}
	}
	if (!cookieRefreshNote.empty()) {
		info += "\n" + cookieRefreshNote;
	}
	return info;
}

string ServerLogin(string User, string Pass)
{
	if (User.empty()) {
		return "路径不可为空";
	}
	if (!isFileExists(User)) {
		return "配置文件不存在";
	}
	Config config = ReadConfigFile(User);
	if (config.path.empty()) {
		return "无法读取配置文件，请检查 JSON 格式";
	}
	ConfigData = config;
	cookieCheckInterval = 0;
	cookieRefreshNote = "";
	if (ConfigData.debug) {
		HostOpenConsole();
	}

	return "配置文件读取成功，修改完配置文件后需要重启 PotPlayer 才能生效";
}

bool isFileExists(string path) {
	return HostFileExist(path);
}

class Config {
	string path;
	string cookie;
	bool autoRefreshCookie = false;
	int uid = 0;
	bool danmakuEnable = true;
	string danmakuFont;
	float danmakuFontSize = 30.0;
	float danmakuOpacity = 0.8;
	float danmakuDisplayArea = 0.8;
	float danmakuStayTime = 15.0;
	bool showRecommendedVideos = true;
	bool debug = false;

	int maxliveroom = 200;
};

Config ReadConfigFile(string file) {
	Config config;
	uintptr handle = HostFileOpen(file);
	if (handle == 0) {
		return config;
	}
	string contents = HostFileRead(handle, 10000);
	HostFileClose(handle);
	JsonReader reader;
	JsonValue root;
	if (reader.parse(contents, root) && root.isObject()) {
		config.path = file;
		config.autoRefreshCookie = root["refresh_token"].isString() && !root["refresh_token"].asString().Trim().empty();
		if (root["cookie"].isString() && !root["cookie"].asString().empty()) {
			config.cookie = root["cookie"].asString();
			array<string> cookies = config.cookie.split(";");
			for (uint i=0; i < cookies.length(); i++) {
				if (cookies[i].Trim().find("DedeUserID=") == 0) {
					config.uid = parseInt(cookies[i].split("=")[1]);
					break;
				}
			}
		}
		if (root["maxliveroom"].isNumeric()) {
			config.maxliveroom = root["maxliveroom"].asInt();
		}
		if (root["danmaku"].isObject()) {
			JsonValue danmaku = root["danmaku"];
			if (danmaku["enable"].isBool()) {
				config.danmakuEnable = danmaku["enable"].asBool();
			}
			if (danmaku["font"].isString()) {
				config.danmakuFont = danmaku["font"].asString();
			}
			if (danmaku["fontSize"].isNumeric()) {
				config.danmakuFontSize = danmaku["fontSize"].asFloat();
			}
			if (danmaku["opacity"].isNumeric()) {
				config.danmakuOpacity = danmaku["opacity"].asFloat();
			}
			if (danmaku["displayArea"].isNumeric()) {
				config.danmakuDisplayArea = danmaku["displayArea"].asFloat();
			}
			if (danmaku["stayTime"].isNumeric()) {
				config.danmakuStayTime = danmaku["stayTime"].asFloat();
			}
		}
		if (root["showRecommendedVideos"].isBool()) {
			config.showRecommendedVideos = root["showRecommendedVideos"].asBool();
		}
		if (root["debug"].isBool()) {
			config.debug = root["debug"].asBool();
		}
	}
	return config;
}

uint status = 0;
string GetStatus()
{
	string info = "";

	switch (status)
	{
	case  1:
		info = "Parsing bilibili playlist";
		break;
	case  2:
		info = "Parsing bilibili video/audio";
		break;
	case  3:
		info = "Parsing bilibili playback link";
		break;
	default:
		info = "Waiting for parsing";
	}

	return info;
}

void log(string item) {
	if (!ConfigData.debug) {
		return;
	}
	HostPrintUTF8(item);
}

void log(string item, string info) {
	log(item + ": " + info);
}

void log(string item, int info) {
	log(item + ": " + info);
}

void refreshCookieIfNeeded() {
	if (!ConfigData.autoRefreshCookie || ConfigData.cookie.empty()) {
		return;
	}
	uint now = HostGetTickCount();
	if (now - lastCookieCheck < cookieCheckInterval) {
		return;
	}
	lastCookieCheck = now;
	cookieCheckInterval = 1800000; // retry errors after 30 minutes
	string helper = HostGetExecuteFolder() + "\\Extension\\Media\\PlayParse\\BilibiliCookieRefresh.exe";
	if (!HostFileExist(helper)) {
		cookieRefreshNote = "未安装 BilibiliCookieRefresh.exe，继续使用已有 Cookie。";
		log(cookieRefreshNote);
		return;
	}
	HostIncTimeOut(15000);
	string result = HostExecuteProgram(helper, HostUrlEncode(ConfigData.path));
	result = result.Trim();
	if (result == "written" || result == "unchanged" || result == "written-unconfirmed" || result == "disabled") {
		Config reloaded = ReadConfigFile(ConfigData.path);
		if (!reloaded.path.empty() && !reloaded.cookie.empty()) {
			ConfigData = reloaded;
		}
		cookieCheckInterval = 21600000; // recheck only on request, at most every six hours
		cookieRefreshNote = result == "written-unconfirmed" ? "新 Cookie 已保存，但 B 站未确认本次续期。" : "";
	} else if (result == "login-needed") {
		cookieRefreshNote = "B 站 Cookie 无法续期，请使用同一登录会话中的新 Cookie 和 refresh_token。";
	} else if (result == "config-error") {
		cookieRefreshNote = "Cookie 自动续期未写回，请检查配置格式、文件占用和写入权限。";
	} else if (result == "busy") {
		cookieCheckInterval = 10000;
		cookieRefreshNote = "";
	} else {
		cookieRefreshNote = "Cookie 自动续期暂未完成，将继续使用已有 Cookie。";
	}
	if (!cookieRefreshNote.empty()) {
		log(cookieRefreshNote);
	}
}

string post(string url, string data="") {
	refreshCookieIfNeeded();
	string Headers = "Referer: https://www.bilibili.com\r\n";
	if (!ConfigData.cookie.empty()) {
		Headers += "Cookie: " + ConfigData.cookie + "\r\n";
	}
	log("request", url);
	return HostUrlGetStringWithAPI(url, BILIBILI_USER_AGENT, Headers, data, true);
}

string apiPost(string api, string data="") {
	return post(host + api);
}

string getMixinKey() {
	JsonReader Reader;
	JsonValue Root;
	string key = "";
	string res = apiPost("/x/web-interface/nav");
	if (Reader.parse(res, Root) && Root.isObject()) {
		if (Root["code"].isInt()) {
			JsonValue wbi_img = Root["data"]["wbi_img"];
			string img_url = wbi_img["img_url"].asString();
			string sub_url = wbi_img["sub_url"].asString();
			array<string> parts = img_url.split("/");
			string img_value = parts[parts.length() - 1].split(".")[0];
			parts = sub_url.split("/");
			string sub_value = parts[parts.length() - 1].split(".")[0];
			string ae = img_value + sub_value;
			array<int> oe = {46, 47, 18, 2, 53, 8, 23, 32, 15, 50, 10, 31, 58, 3, 45, 35, 27, 43, 5, 49, 33, 9, 42, 19, 29, 28, 14, 39, 12, 38, 41, 13, 37, 48, 7, 16, 24, 55, 40, 61, 26, 17, 0, 1, 60, 51, 30, 4, 22, 25, 54, 21, 56, 59, 6, 63, 57, 62, 11, 36, 20, 34, 44, 52};
			for (uint i = 0; i < oe.length(); i++) {
				key += ae.substr(oe[i], 1);
			}
		}
	}
	if (key.empty()) {
		return key;
	}
	return key.substr(0,32);
}

string encWbi(string params) {
	if (mixin_key.empty()) {
		mixin_key = getMixinKey();
	}
	array<string> lst = params.split("&");
	lst.sortAsc();
	string newParams;
	for (uint i = 0; i < lst.length(); i++)
	{
		newParams += lst[i];
		if (i != lst.length() - 1)
			newParams += "&";
	}
	return HostHashMD5(newParams + mixin_key);
}

uint gettid(string path) {
	array<string> urls = { 'www.bilibili.com/v/anime/serial', 'www.bilibili.com/v/anime/finish', 'www.bilibili.com/v/anime/information', 'www.bilibili.com/v/anime/offical', 'www.bilibili.com/anime', 'www.bilibili.com/movie', 'www.bilibili.com/v/guochuang/chinese', 'www.bilibili.com/v/guochuang/original', 'www.bilibili.com/v/guochuang/puppetry', 'www.bilibili.com/v/guochuang/motioncomic', 'www.bilibili.com/v/guochuang/information', 'www.bilibili.com/guochuang', 'www.bilibili.com/tv', 'www.bilibili.com/documentary', 'www.bilibili.com/v/douga/mad', 'www.bilibili.com/v/douga/mmd', 'www.bilibili.com/v/douga/voice', 'www.bilibili.com/v/douga/garage_kit', 'www.bilibili.com/v/douga/tokusatsu', 'www.bilibili.com/v/douga/acgntalks', 'www.bilibili.com/v/douga/other', 'www.bilibili.com/v/douga', 'www.bilibili.com/v/game/stand_alone', 'www.bilibili.com/v/game/esports', 'www.bilibili.com/v/game/mobile', 'www.bilibili.com/v/game/online', 'www.bilibili.com/v/game/board', 'www.bilibili.com/v/game/gmv', 'www.bilibili.com/v/game/music', 'www.bilibili.com/v/game/mugen', 'www.bilibili.com/v/game', 'www.bilibili.com/v/kichiku/guide', 'www.bilibili.com/v/kichiku/mad', 'www.bilibili.com/v/kichiku/manual_vocaloid', 'www.bilibili.com/v/kichiku/theatre', 'www.bilibili.com/v/kichiku/course', 'www.bilibili.com/v/kichiku', 'www.bilibili.com/v/music/original', 'www.bilibili.com/v/music/cover', 'www.bilibili.com/v/music/perform', 'www.bilibili.com/v/music/vocaloid', 'www.bilibili.com/v/music/live', 'www.bilibili.com/v/music/mv', 'www.bilibili.com/v/music/commentary', 'www.bilibili.com/v/music/tutorial', 'www.bilibili.com/v/music/other', 'www.bilibili.com/v/music', 'www.bilibili.com/v/dance/otaku', 'www.bilibili.com/v/dance/hiphop', 'www.bilibili.com/v/dance/star', 'www.bilibili.com/v/dance/china', 'www.bilibili.com/v/dance/three_d', 'www.bilibili.com/v/dance/demo', 'www.bilibili.com/v/dance', 'www.bilibili.com/v/cinephile/cinecism', 'www.bilibili.com/v/cinephile/montage', 'www.bilibili.com/v/cinephile/shortfilm', 'www.bilibili.com/v/cinephile/trailer_info', 'www.bilibili.com/v/cinephile', 'www.bilibili.com/v/ent/variety', 'www.bilibili.com/v/ent/talker', 'www.bilibili.com/v/ent/fans', 'www.bilibili.com/v/ent/celebrity', 'www.bilibili.com/v/ent', 'www.bilibili.com/v/knowledge/science', 'www.bilibili.com/v/knowledge/social_science', 'www.bilibili.com/v/knowledge/humanity_history', 'www.bilibili.com/v/knowledge/business', 'www.bilibili.com/v/knowledge/campus', 'www.bilibili.com/v/knowledge/career', 'www.bilibili.com/v/knowledge/design', 'www.bilibili.com/v/knowledge/skill', 'www.bilibili.com/v/knowledge', 'www.bilibili.com/v/tech/digital', 'www.bilibili.com/v/tech/application', 'www.bilibili.com/v/tech/computer_tech', 'www.bilibili.com/v/tech/industry', 'www.bilibili.com/v/tech', 'www.bilibili.com/v/information/hotspot', 'www.bilibili.com/v/information/global', 'www.bilibili.com/v/information/social', 'www.bilibili.com/v/information/multiple', 'www.bilibili.com/v/information', 'www.bilibili.com/v/food/make', 'www.bilibili.com/v/food/detective', 'www.bilibili.com/v/food/measurement', 'www.bilibili.com/v/food/rural', 'www.bilibili.com/v/food/record', 'www.bilibili.com/v/food', 'www.bilibili.com/v/life/funny', 'www.bilibili.com/v/life/parenting', 'www.bilibili.com/v/life/travel', 'www.bilibili.com/v/life/rurallife', 'www.bilibili.com/v/life/home', 'www.bilibili.com/v/life/handmake', 'www.bilibili.com/v/life/painting', 'www.bilibili.com/v/life/daily', 'www.bilibili.com/v/life', 'www.bilibili.com/v/car/racing', 'www.bilibili.com/v/car/modifiedvehicle', 'www.bilibili.com/v/car/newenergyvehicle', 'www.bilibili.com/v/car/touringcar', 'www.bilibili.com/v/car/motorcycle', 'www.bilibili.com/v/car/strategy', 'www.bilibili.com/v/car/life', 'www.bilibili.com/v/car', 'www.bilibili.com/v/fashion/makeup', 'www.bilibili.com/v/fashion/cos', 'www.bilibili.com/v/fashion/clothing', 'www.bilibili.com/v/fashion/trend', 'www.bilibili.com/v/fashion', 'www.bilibili.com/v/sports/basketball', 'www.bilibili.com/v/sports/football', 'www.bilibili.com/v/sports/aerobics', 'www.bilibili.com/v/sports/athletic', 'www.bilibili.com/v/sports/culture', 'www.bilibili.com/v/sports/comprehensive', 'www.bilibili.com/v/sports', 'www.bilibili.com/v/animal/cat', 'www.bilibili.com/v/animal/dog', 'www.bilibili.com/v/animal/reptiles', 'www.bilibili.com/v/animal/wild_animal', 'www.bilibili.com/v/animal/second_edition', 'www.bilibili.com/v/animal/animal_composite', 'www.bilibili.com/v/animal', 'www.bilibili.com/v/life/funny', 'www.bilibili.com/v/game/stand_alone' };
	array<uint> tids = { 33, 32, 51, 152, 13, 23, 153, 168, 169, 195, 170, 167, 11, 177, 24, 25, 47, 210, 86, 253, 27, 1, 17, 171, 172, 65, 173, 121, 136, 19, 4, 22, 26, 126, 216, 127, 119, 28, 31, 59, 30, 29, 193, 243, 244, 130, 3, 20, 198, 199, 200, 154, 156, 129, 182, 183, 85, 184, 181, 71, 241, 242, 137, 5, 201, 124, 228, 207, 208, 209, 229, 122, 36, 95, 230, 231, 232, 188, 203, 204, 205, 206, 202, 76, 212, 213, 214, 215, 211, 138, 254, 250, 251, 239, 161, 162, 21, 160, 245, 246, 246, 248, 240, 227, 176, 223, 157, 252, 158, 159, 155, 235, 249, 164, 236, 237, 238, 234, 218, 219, 222, 221, 220, 75, 217, 138, 17 };
	// array<string> names = { '连载动画', '完结动画', '资讯', '官方延伸', '番剧', '电影', '国产动画', '国产原创相关', '布袋戏', '动态漫·广播剧', '资讯', '国创', '电视剧', '纪录片', 'MAD·AMV', 'MMD·3D', '短片·手书·配音', '手办·模玩', '特摄', '动漫杂谈', '综合', '动画', '单机游戏', '电子竞技', '手机游戏', '网络游戏', '桌游棋牌', 'GMV', '音游', 'Mugen', '游戏', '鬼畜调教', '音MAD', '人力VOCALOID', '鬼畜剧场', '教程演示', '鬼畜', '原创音乐', '翻唱', '演奏', 'VOCALOID·UTAU', '音乐现场', 'MV', '乐评盘点', '音乐教学', '音乐综合', '音乐', '宅舞', '街舞', '明星舞蹈', '中国舞', '舞蹈综合', '舞蹈教程', '舞蹈', '影视杂谈', '影视剪辑', '小剧场', '预告·资讯', '影视', '综艺', '娱乐杂谈', '粉丝创作', '明星综合', '娱乐', '科学科普', '社科·法律·心理', '人 文历史', '财经商业', '校园学习', '职业职场', '设计·创意', '野生技能协会', '知识', '数码', '软件应用', '计算机技术', '科 工机械', '科技', '热点', '环球', '社会', '综合', '资讯', '美食制作', '美食侦探', '美食测评', '田园美食', '美食记录', '美食', '搞笑', '亲子', '出行', '三农', '家居房产', '手工', '绘画', '日常', '生活', '赛车', '改装玩车', '新能源车', '房车', '摩托车', '购车攻略', '汽车生活', '汽车', '美妆护肤', '仿妆cos', '穿搭', '时尚潮流', '时尚', '篮球', '足球', '健身', ' 竞技体育', '运动文化', '运动综合', '运动', '喵星人', '汪星人', '小宠异宠', '野生动物', '动物二创', '动物综合', '动物圈', '搞笑', '单机游戏' };
	for (uint i = 0; i < urls.size(); i++) {
		if (path.find(urls[i]) >= 0) {
			return tids[i];
		}
	}
	return 0;
}

// 分P
array<dictionary> VideoPages(string id) {
	array<dictionary> videos;
	if (id.empty()) {
		return videos;
	}
	string res;
	if (id.find("BV") == 0) {
		res = apiPost("/x/web-interface/view?bvid=" + id);
	} else {
		res = apiPost("/x/web-interface/view?aid=" + id);
	}
	string bvid;
	if (!res.empty()) {
		JsonReader Reader;
		JsonValue Root;
		if (Reader.parse(res, Root) && Root.isObject()) {
			if (Root["code"].asInt() == 0) {
				bvid = Root["data"]["bvid"].asString();
				JsonValue data = Root["data"]["pages"];
				if (data.isArray()) {
					for (int i = 0; i < data.size(); i++) {
						JsonValue item = data[i];
						if (item.isObject()) {
							dictionary video;
							video["title"] = item["part"].asString();
							video["duration"] = item["duration"].asInt() * 1000;
							video["url"] = "https://www.bilibili.com/video/" + bvid + "?p=" + item["page"].asInt();
							video["thumbnail"] = item["first_frame"].asString();
							video["author"] = Root["data"]["owner"]["name"].asString();
							videos.insertLast(video);
						}
					}
				}
			}
		}
	}
	if (videos.length() >= 2 || !ConfigData.showRecommendedVideos) {
		return videos;
	}
	res = apiPost("/x/web-interface/archive/related?bvid=" + bvid);
	if (!res.empty()) {
		JsonReader Reader;
		JsonValue Root;
		if (Reader.parse(res, Root) && Root.isObject()) {
			if (Root["code"].asInt() == 0) {
				JsonValue data = Root["data"];
				if (data.isArray()) {
					for (int i = 0; i < data.size(); i++) {
						JsonValue item = data[i];
						if (item.isObject()) {
							dictionary video;
							video["title"] = item["title"].asString();
							video["duration"] = item["duration"].asInt() * 1000;
							video["url"] = "https://www.bilibili.com/video/" + item["bvid"].asString();
							video["thumbnail"] = item["pic"].asString();
							video["author"] = item["owner"]["name"].asString();
							videos.insertLast(video);
						}
					}
				}
			}
		}
	}
	return videos;
}

string makeWebUrl(string path) {
	array<string> strs = path.split("?");
	if (strs.length() <= 1) {
		return path;
	}
	string url = strs[0];
	string p = parse(path, "p");
	if (p.empty() || p == "1") {
		return url;
	}
	return url + "?p=" + p;
}

string bilibiliSubtitleHelper() {
	return HostGetExecuteFolder() + "\\Extension\\Media\\PlayParse\\BilibiliLiveDanmaku.exe";
}

string danmakuStyleArgs() {
	return " -font=" + HostUrlEncode(ConfigData.danmakuFont) +
		" -size=" + ConfigData.danmakuFontSize + " -opacity=" + ConfigData.danmakuOpacity +
		" -area=" + ConfigData.danmakuDisplayArea + " -stay=" + ConfigData.danmakuStayTime;
}

void addVideoSubtitles(dictionary &MetaData, const string &in cid, const string &in title, JsonValue &in subs) {
	string helper = bilibiliSubtitleHelper();
	if (!HostFileExist(helper)) {
		return;
	}
	string args = "-vod -cid=" + cid + danmakuStyleArgs();
	array<dictionary> tracks;
	dictionary danmaku;
	danmaku["name"] = "【弹幕】" + title;
	danmaku["langCode"] = "zxx";
	tracks.insertLast(danmaku);
	if (subs.isArray()) {
		for (int i = 0; i < subs.size(); i++) {
			JsonValue sub = subs[i];
			string source = HostUrlEncode(sub["subtitle_url"].asString());
			if (source.empty() || source.length() > 4096) {
				continue;
			}
			if (args.length() + source.length() > 24000) {
				break;
			}
			args += " -source=" + source;
			dictionary track;
			track["name"] = "【字幕】" + sub["lan_doc"].asString();
			track["langCode"] = sub["lan"].asString();
			tracks.insertLast(track);
		}
	}
	string base = HostExecuteProgram(helper, args);
	if (base.find("http://127.0.0.1:") != 0) {
		return;
	}
	tracks[0]["url"] = base + "danmaku.ass";
	for (uint i = 1; i < tracks.size(); i++) {
		tracks[i]["url"] = base + (i - 1) + ".srt";
	}
	MetaData["subtitle"] = tracks;
}

void collectDashUrls(JsonValue stream, array<string> &inout urls) {
	string base = stream["baseUrl"].asString();
	if (!base.empty() && urls.find(base) < 0) {
		urls.insertLast(base);
	}
	JsonValue backups = stream["backupUrl"];
	for (uint i = 0; i < backups.size(); i++) {
		string backup = backups[i].asString();
		if (!backup.empty() && urls.find(backup) < 0) {
			urls.insertLast(backup);
		}
	}
}

string dashPlaybackUrl(JsonValue stream) {
	array<string> urls;
	collectDashUrls(stream, urls);
	if (urls.empty()) {
		return "";
	}
	setBilibiliPlaybackHeaders(urls[0]);
	return urls[0];
}

string playbackLineLabel(const string &in quality, bool backup) {
	return backup ? "- " + quality + " 备份" : quality;
}

class DashVideoTrack {
	int quality;
	int codec;
	int itag = 0;
	int backupItag = 0;
	array<string> urls;
}

// PotPlayer only pairs recognized DASH video itags with a separate audio track.
// Reserve the normal IDs first, then use spare video IDs for alternate URLs.
void assignDashItags(array<DashVideoTrack@> &in tracks) {
	array<int> available = {160,278,394,330,694,133,242,395,331,695,597,598,
		100,101,134,243,396,332,696,135,244,397,333,697,102,136,247,398,
		298,302,334,698,137,248,399,299,303,335,699,264,271,400,304,308,
		336,700,138,266,272,313,314,315,337,401,701,402,571,702};
	for (uint i = 0; i < tracks.length(); i++) {
		DashVideoTrack@ track = tracks[i];
		int idx = available.find(getTrueItag(track.quality * 10 + track.codec));
		if (idx >= 0) {
			track.itag = available[idx];
			available.removeAt(idx);
		}
	}
	for (uint i = 0; i < tracks.length() && !available.empty(); i++) {
		if (tracks[i].itag == 0) {
			tracks[i].itag = available[0];
			available.removeAt(0);
		}
	}
	for (uint i = 0; i < tracks.length() && !available.empty(); i++) {
		if (tracks[i].urls.length() > 1) {
			tracks[i].backupItag = available[0];
			available.removeAt(0);
		}
	}
}

string appendDashVideo(JsonValue videos, array<dictionary> &QualityList) {
	array<DashVideoTrack@> tracks;
	for (uint i = 0; i < videos.size(); i++) {
		int quality = videos[i]["id"].asInt();
		int codec = videos[i]["codecid"].asInt();
		DashVideoTrack@ track;
		for (uint j = 0; j < tracks.length(); j++) {
			if (tracks[j].quality == quality && tracks[j].codec == codec) {
				@track = tracks[j];
				break;
			}
		}
		bool isNew = track is null;
		if (isNew) {
			@track = DashVideoTrack();
			track.quality = quality;
			track.codec = codec;
		}
		collectDashUrls(videos[i], track.urls);
		if (isNew && !track.urls.empty()) {
			tracks.insertLast(track);
		}
	}
	assignDashItags(tracks);
	string url;
	for (uint i = 0; i < tracks.length(); i++) {
		DashVideoTrack@ track = tracks[i];
		if (track.itag == 0) {
			continue;
		}
		url = track.urls[0];
		if (@QualityList is null) {
			setBilibiliPlaybackHeaders(url);
			continue;
		}
		uint lineCount = track.backupItag == 0 ? 1 : 2;
		for (uint line = 0; line < lineCount; line++) {
			dictionary item;
			string label = playbackLineLabel(getVideoquality(track.quality) + getCodec(track.codec), line != 0);
			string trackUrl = track.urls[line];
			setBilibiliPlaybackHeaders(trackUrl);
			item["url"] = trackUrl;
			item["quality"] = label;
			item["qualityDetail"] = label;
			item["itag"] = line == 0 ? track.itag : track.backupItag;
			QualityList.insertLast(item);
		}
	}
	return url;
}

string Video(string bvid, const string &in path, dictionary &MetaData, array<dictionary> &QualityList) {
	log("--------------------------------------------------");
	string res;
	string aid;
	string title;
	string url;
	JsonReader reader;
	JsonValue root;
	int qn = 127;
	string cid = parse(path, "cid");
	int p = parseInt(parse(path, "p", "1"));
	bool ispgc = false;
	string webUrl = path;
	JsonValue subs;
	res = apiPost("/x/web-interface/view?bvid=" + bvid);
	if (res.empty()) {
		return url;
	}
	if (reader.parse(res, root) && root.isObject()) {
		if (root["code"].asInt() == 0) {
			JsonValue data = root["data"];
			aid = data["aid"].asString();
			if (!cid.empty()) {
				for (int i = 0; i < data["pages"].size(); i++) {
					if (data["pages"][i]["cid"].asString() == cid) {
						p = i + 1;
						break;
					}
				}
			}
			if (p < 1 || p > data["pages"].size()) {
				return url;
			}
			cid = data["pages"][p-1]["cid"].asString();
			title = data["pages"][p-1]["part"].asString();
			MetaData["author"] = data["owner"]["name"].asString();
			MetaData["viewCount"] = data["stat"]["view"].asString();
			MetaData["likeCount"] = data["stat"]["like"].asString();
			MetaData["thumbnail"] = data["pic"].asString();
			string desc = data["desc"].asString();
			if (desc.empty()) {
				MetaData["content"] = title;
			} else {
				MetaData["content"] = title + " | " + desc;
			}
			JsonValue redirect_url = data["redirect_url"];
			if (redirect_url.isString() && redirect_url.asString().find("bangumi/play/ep") >= 0) {
				webUrl = redirect_url.asString();
				ispgc = true;
			}
			MetaData["webUrl"] = makeWebUrl(webUrl);
		} else {
			return url;
		}
	}

	res = apiPost("/x/player/wbi/v2?bvid=" + bvid + "&cid=" + cid);
	if (!res.empty() && reader.parse(res, root) && root.isObject()) {
		if (root["code"].asInt() == 0) {
			JsonValue data = root["data"];
			subs = data["subtitle"]["subtitles"];
			JsonValue points = data["view_points"];
			if (points.isArray()) {
				array<dictionary> chapt;
				for (int i = 0; i < points.size(); i++) {
					JsonValue point = points[i];
					dictionary item;
					item["title"] = point["content"].asString();
					item["time"] = formatUInt(point["from"].asInt() * 1000);
					chapt.insertLast(item);
				}
				if (!chapt.empty() && (@QualityList !is null)) {
					MetaData["chapter"] = chapt;
				}
			}
		}
	}
	status = 3;
	if (ispgc) {
		res = apiPost("/pgc/player/web/playurl?avid=" + aid + "&cid=" + cid + "&qn=" + qn + "&fnval=4048&fourk=1");
	} else {
		res = apiPost("/x/player/playurl?avid=" + aid + "&cid=" + cid + "&qn=" + qn + "&fnval=4048&fourk=1");
	}
	if (res.empty()) {
		return url;
	}
	if (reader.parse(res, root) && root.isObject()) {
		if (root["code"].asInt() == 0) {
			JsonValue data;
			if (ispgc) {
				data = root["result"];
				JsonValue clip_info_list = data["clip_info_list"];
				if (clip_info_list.isArray() && clip_info_list.size() > 0) {
					array<dictionary> chapt;
					for (int i = 0; i < clip_info_list.size(); i++) {
						JsonValue chapter = clip_info_list[i];
						if (chapter.isObject()) {
							if (chapter["clipType"].asString() == "CLIP_TYPE_OP") {
								dictionary startItem;
								startItem["title"] = "哔哩哔哩-片头";
								startItem["time"] = formatUInt((chapter["start"].asInt() == 0 ? chapter["start"].asInt() : chapter["start"].asInt() + 1) * 1000);
								chapt.insertLast(startItem);
								dictionary contentItem;
								contentItem["title"] = "哔哩哔哩-正片";
								contentItem["time"] = formatUInt((chapter["end"].asInt() - 1) * 1000);
								chapt.insertLast(contentItem);
							} else if (chapter["clipType"].asString() == "CLIP_TYPE_ED") {
								dictionary endItem;
								endItem["title"] = "哔哩哔哩-片尾";
								endItem["time"] = formatUInt((chapter["start"].asInt() + 1) * 1000);
								chapt.insertLast(endItem);
							}
						}
					}
					if (!chapt.empty() && (@QualityList !is null)) {
						MetaData["chapter"] = chapt;
					}
				}
			} else {
				data = root["data"];
			}

			if (data["dash"].isObject()) {
				url = appendDashVideo(data["dash"]["video"], QualityList);
				if (data["dash"]["dolby"]["audio"].isArray()){
					string dolbyquality;
					dolbyquality = formatFloat(data["dash"]["dolby"]["audio"][0]["bandwidth"].asInt() / 1000.0, "", 0, 1) + "K";
					dictionary dolbyqualityitem;
					dolbyqualityitem["url"] = dashPlaybackUrl(data["dash"]["dolby"]["audio"][0]);
					dolbyqualityitem["quality"] = "EC-3 " + dolbyquality;
					dolbyqualityitem["qualityDetail"] = dolbyqualityitem["quality"];
					dolbyqualityitem["itag"] = 328;
					QualityList.insertLast(dolbyqualityitem);
				}
				if (data["dash"]["flac"].isObject()){
					string flacquality;
					flacquality = formatFloat(data["dash"]["flac"]["audio"]["bandwidth"].asInt() / 1000.0, "", 0, 1) + "K";
					dictionary flacqualityitem;
					flacqualityitem["url"] = dashPlaybackUrl(data["dash"]["flac"]["audio"]);
					flacqualityitem["quality"] = "FLAC" +flacquality;
					flacqualityitem["qualityDetail"] = flacqualityitem["quality"];
					flacqualityitem["itag"] = 258;
					QualityList.insertLast(flacqualityitem);
				}
				JsonValue audios = data["dash"]["audio"];
				if (@QualityList !is null) {
					for (int i = 0; i < audios.size(); i++) {
						string audioquality;
						audioquality = formatFloat(audios[i]["bandwidth"].asInt() / 1000.0, "", 0, 1) + "K";
						dictionary audioqualityitem;
						int audioid = audios[i]["id"].asInt();
						int audioitag = getAudioItag(audioid);
						audioqualityitem["url"] = dashPlaybackUrl(audios[i]);
						audioqualityitem["quality"] =  "AAC " + audioquality;
						audioqualityitem["qualityDetail"] = audioqualityitem["quality"];
						audioqualityitem["itag"] = audioitag;
						QualityList.insertLast(audioqualityitem);
					}
				}
			} else if (data["durl"].isArray()) {
				url = data["durl"][0]["url"].asString();
				qn = data["quality"].asInt();
				dictionary qualityitem;
				int codecid = data["video_codecid"].asInt();
				JsonValue qualities = data["accept_quality"];
				if (@QualityList !is null) {
					for (uint i = 0; i < qualities.size(); i++) {
						int quality = qualities[i].asInt();
						dictionary qualityitem;
						int quality_codecid;
						if (quality == qn) {
							qualityitem["url"] = url;
							quality_codecid = codecid;
						} else {
							string quality_res;
							if (ispgc) {
								quality_res = apiPost("/pgc/player/web/playurl?avid=" + aid + "&cid=" + cid + "&qn=" + quality + "&fnval=4048&fourk=1");
							} else {
								quality_res = apiPost("/x/player/playurl?avid=" + aid + "&cid=" + cid + "&qn=" + quality + "&fnval=4048&fourk=1");
							}
							JsonValue temp;
							if (reader.parse(quality_res, temp) && temp.isObject()) {
								if (temp["code"].asInt() != 0) {
									continue;
								}
								JsonValue quality_data;
								if (ispgc) {
									quality_data = temp["result"];
								} else {
									quality_data = temp["data"];
								}
								if (quality_data["durl"].isArray()) {
									qualityitem["url"] = quality_data["durl"][0]["url"].asString();
									quality_codecid = quality_data["video_codecid"].asInt();
								}
							}
						}
						int itag = quality * 10 + quality_codecid;
						int trueitag = getTrueItag(itag);
						qualityitem["quality"] = getVideoquality(quality) + getCodec(quality_codecid);
						qualityitem["qualityDetail"] = qualityitem["quality"];
						qualityitem["itag"] = trueitag;
						QualityList.insertLast(qualityitem);
					}
					if (QualityList.length() == 1) {
						dictionary qualityitem2;
						if (data["durl"][0]["backup_url"].isArray() && data["durl"][0]["backup_url"].size() > 0) {
							qualityitem2["url"] = data["durl"][0]["backup_url"][0].asString();
						} else {
							qualityitem2["url"] = url;
						}
						qualityitem2["quality"] = playbackLineLabel(getVideoquality(qn) + getCodec(codecid), true);
						qualityitem2["qualityDetail"] = qualityitem2["quality"];
						qualityitem2["itag"] = 1;
						QualityList.insertLast(qualityitem2);
					}
				}
			}
		} else {
			return url;
		}
	}
	if (ConfigData.danmakuEnable && !url.empty() && !cid.empty()) {
		addVideoSubtitles(MetaData, cid, title, subs);
	}
	if (!title.empty()) {
		log("title", title);
	}
	log("aid", aid);
	log("bvid", bvid);
	log("cid", cid);
	log("url", url);

	return url;
}

array<dictionary> watchlater() {
	array<dictionary> videos;
	string res = apiPost("/x/v2/history/toview");
	if (!res.empty()) {
		JsonReader Reader;
		JsonValue Root;
		if (Reader.parse(res, Root) && Root.isObject()) {
			if (Root["code"].asInt() == 0) {
				JsonValue data = Root["data"]["list"];
				if (data.isArray()) {
					for (int i = 0; i < data.size(); i++) {
						JsonValue item = data[i];
						if (item.isObject()) {
							dictionary video;
							int p = item["page"]["page"].asInt();
							if (p == 1) {
								video["title"] = item["title"].asString();
							} else {
								video["title"] = item["title"].asString() + " | " + item["page"]["part"].asString();
							}
							video["duration"] = item["duration"].asInt() * 1000;
							video["url"] = "https://www.bilibili.com/video/" + item["bvid"].asString() + "?p=" + p;
							video["thumbnail"] = item["pic"].asString();
							video["author"] = item["owner"]["name"].asString();
							videos.insertLast(video);
						}
					}
				}
			}
		}
	}
	return videos;
}

array<dictionary> History() {
	array<dictionary> videos;
	uint max = 0;
	uint ps = 20;
	string res = apiPost("/x/web-interface/history/cursor?max=" + max + "&ps=" + ps);
	if (!res.empty()) {
		JsonReader Reader;
		JsonValue Root;
		if (Reader.parse(res, Root) && Root.isObject()) {
			if (Root["code"].asInt() == 0) {
				JsonValue data = Root["data"]["list"];
				if (data.isArray()) {
					for (int i = 0; i < data.size(); i++) {
						JsonValue item = data[i];
						string type = item["history"]["business"].asString();
						// archive live pgc
						if (type == "archive" || type == "live") {
							if (item.isObject()) {
								dictionary video;
								video["thumbnail"] = item["cover"].asString();
								video["author"] = item["author_name"].asString();
								if (type == "live") {
									if (item["live_status"].asInt() != 1) {
										continue;
									}
									video["title"] = "直播 | " + item["title"].asString();
									video["url"] = item["uri"].asString();
								} else if (type == "archive") {
									int p = item["history"]["page"].asInt();
									if (p == 1) {
										video["title"] = item["title"].asString();
									} else {
										video["title"] = item["title"].asString() + " | " + item["history"]["part"].asString();
									}
									video["duration"] = item["duration"].asInt() * 1000;
									video["url"] = "https://www.bilibili.com/video/" + item["history"]["bvid"].asString() + "?p=" + p;
								} else {
									continue;
								}
								videos.insertLast(video);
							}
						}
					}
				}
			}
		}
	}
	return videos;
}

string parse(string url, string key, string defaultValue="") {
	string value = HostRegExpParse(url, "\\?" + key + "=([^&]+)");
	if (!value.empty()) {
		return value;
	}
	value = HostRegExpParse(url, "&" + key + "=([^&]+)");
	if (!value.empty()) {
		return value;
	}

	value = defaultValue;
	return value;
}

string parseBVId(string url) {
	return HostRegExpParse(url, "(BV[a-zA-Z0-9]+)");
}

string parseAVId(string url) {
	return HostRegExpParse(url, "av([0-9]+)");
}

int parseTime(string s) {
	array<string> strs = s.split(":");
	int t = 0;
	if (strs.length() == 1) {
		t = parseInt(strs[0]) * 1000;
	}
	else if (strs.length() == 2) {
		t = (parseInt(strs[0])*60 + parseInt(strs[1]))*1000;
	} else if (strs.length() == 3) {
		t = (parseInt(strs[0])*3600 + parseInt(strs[1])*60 + parseInt(strs[2]))*1000;
	}
	return t;
}

array<dictionary> Channel(string path) {
	array<dictionary> videos;
	int ps = 100;
	int pn = 1;
	string uid = HostRegExpParse(path, "/([0-9]+)/lists");
	string sid = HostRegExpParse(path, "lists/([0-9]+)");
	if (sid.empty()) {
		return videos;
	}
	string baseurl;
	string type = parse(path, "type", "season");
	bool isCollection = type == "season";
	if (isCollection) {
		baseurl = "/x/polymer/web-space/seasons_archives_list?mid=" + uid + "&season_id=" + sid + "&sort_reverse=" + parse(path, "sort_reverse", "false") + "&page_size=" + ps;
	} else {
		baseurl = "/x/series/archives?mid=" + uid + "&series_id=" + sid + "&sort=desc" + "&ps=" + ps;
	}
	while (true){
		string url;
		if (isCollection) {
			url = baseurl + "&page_num=" + pn;
		} else {
			url = baseurl + "&pn=" + pn;
		}
		string res = apiPost(url);
		if (!res.empty()) {
			JsonReader Reader;
			JsonValue Root;
			if (Reader.parse(res, Root) && Root.isObject()) {
				if (Root["code"].asInt() == 0) {
					JsonValue data = Root["data"]["archives"];
					if (data.isArray()) {
						for (int i = 0; i < data.size(); i++) {
							JsonValue item = data[i];
							if (item.isObject()) {
								dictionary video;
								video["title"] = item["title"].asString();
								video["duration"] = item["duration"].asInt() * 1000;
								video["url"] = "https://www.bilibili.com/video/" + item["bvid"].asString();
								video["thumbnail"] = item["pic"].asString();
								videos.insertLast(video);
							}
						}
					}
					JsonValue page = Root["data"]["page"];
					if (isCollection) {
						if (page["page_num"].asInt() * page["page_size"].asInt() >= page["total"].asInt()) {
							break;
						}
					} else {
						if (page["num"].asInt() * page["size"].asInt() >= page["total"].asInt()) {
							break;
						}
					}
					pn += 1;
				} else {
					return videos;
				}
			}
		} else {
			return videos;
		}
	}

	return videos;
}

array<dictionary> spaceVideo(string path) {
	array<dictionary> videos;
	int ps = 50;
	int page = parseInt(parse(path, "pn", "1"));
	int pn = page;
	string baseurl = "/x/space/wbi/arc/search?";
	string params1;
	string params2;
	params1 += "keyword=" + parse(path, "keyword");
	params1 += "&mid=" + HostRegExpParse(path, "/([0-9]+)");
	params1 += "&order=" + parse(path, "order", "pubdate");

	params2 += "&ps=" + ps;
	params2 += "&tid=" + parse(path, "tid", "0");
	while (true) {
		if (pn - page >= 10) {
			break;
		}
		string params = params1 + "&pn=" + pn + params2;
		string w_rid = encWbi(params);
		params += "&w_rid=" + w_rid;

		string url = baseurl + params;
		string res = apiPost(url);
		if (!res.empty()) {
			JsonReader Reader;
			JsonValue Root;
			if (Reader.parse(res, Root) && Root.isObject()) {
				if (Root["code"].asInt() == 0) {
					JsonValue data = Root["data"]["list"]["vlist"];
					if (data.isArray()) {
						for (int i = 0; i < data.size(); i++) {
							JsonValue item = data[i];
							if (item.isObject()) {
								dictionary video;
								video["title"] = item["title"].asString();
								video["duration"] = parseTime(item["length"].asString());
								video["url"] = "https://www.bilibili.com/video/" + item["bvid"].asString();
								video["thumbnail"] = item["pic"].asString();
								video["author"] = item["author"].asString();
								videos.insertLast(video);
							}
						}
					}
					JsonValue page = Root["data"]["page"];
					if (page["pn"].asInt() * page["ps"].asInt() >= page["count"].asInt()) {
						break;
					}
					pn += 1;
				} else {
					return videos;
				}
			}
		} else {
			return videos;
		}
	}
	return videos;
}

array<dictionary> spaceAudio(string path) {
	array<dictionary> audios;
	int ps = 50;
	int pn = 1;
	string baseurl = "/audio/music-service/web/song/upper?";
	baseurl += "uid=" + HostRegExpParse(path, "/([0-9]+)");
	baseurl += "&ps=" + ps;
	baseurl += "&order=" + parse(path, "order", "1");
	while (true) {
		string url = baseurl + "&pn=" + pn;
		string res = apiPost(url);
		if (!res.empty()) {
			JsonReader Reader;
			JsonValue Root;
			if (Reader.parse(res, Root) && Root.isObject()) {
				if (Root["code"].asInt() == 0) {
					JsonValue data = Root["data"]["data"];
					if (data.isArray()) {
						for (int i = 0; i < data.size(); i++) {
							JsonValue item = data[i];
							if (item.isObject()) {
								dictionary audio;
								audio["title"] = item["title"].asString();
								audio["duration"] = item["duration"].asInt() * 1000;
								audio["url"] = "https://www.bilibili.com/audio/au" + item["id"].asString();
								audio["thumbnail"] = item["cover"].asString();
								audios.insertLast(audio);
							}
						}
					}
					if (Root["data"]["curPage"].asInt() >= Root["data"]["pageCount"].asInt()) {
						break;
					}
					pn += 1;
				} else {
					return audios;
				}
			}
		} else {
			return audios;
		}
	}
	return audios;
}

array<dictionary> FavList(string path) {
	JsonReader Reader;
	array<dictionary> videos;
	string fid = parse(path, "fid");
	if (fid.empty()) {
		fid = parse(path, "searchFid");
	}
	if (fid.empty()) {
		fid = HostRegExpParse(path, "/medialist/detail/ml([0-9]+)");
	}
	if (fid.empty()) {
		string mid = HostRegExpParse(path, "bilibili.com/([0-9]+)");
		if (mid.empty()) {
			mid = "" + ConfigData.uid;
		}
		string res = apiPost("/x/v3/fav/folder/created/list-all?up_mid=" + mid);
		if (res.empty()) {
			return videos;
		}
		JsonValue Root;
		if (Reader.parse(res, Root) && Root.isObject()) {
			if (Root["code"].asInt() == 0) {
				JsonValue data = Root["data"]["list"];
				if (data.isArray()) {
					fid = "" + data[0]["id"].asInt();
				}
			}
		}
	}
	if (fid.empty()) {
		return videos;
	}
	int pn = 1;
	int ps = 20;
	string baseurl;
	string url;
	string ftype = parse(path, "ftype");
	// 订阅和收藏
	if (ftype == "collect") {
		baseurl = "/x/space/fav/season/list?season_id=" + fid;
	} else {
		baseurl = "/x/v3/fav/resource/list?media_id=" + fid + "&ps=" + ps;
		baseurl += "&keyword=" + parse(path, "keyword");
		baseurl += "&order=" + parse(path, "order", "mtime");
		// url += "&type=" + parse(path, "type", "0");
		baseurl += "&tid=" + parse(path, "tid", "0");
	}
	while (true) {
		if (ftype == "collect") {
			url = baseurl;
		} else {
			url = baseurl + "&pn=" + pn;
		}
		string res = apiPost(url);
		if (res.empty()) {
			return videos;
		}
		JsonValue Root;
		if (Reader.parse(res, Root) && Root.isObject()) {
			if (Root["code"].asInt() == 0) {
				JsonValue data = Root["data"]["medias"];
				if (data.isArray()) {
					for (int i = 0; i < data.size(); i++) {
						JsonValue item = data[i];
						if (item.isObject()) {
							dictionary video;
							video["title"] = item["title"].asString();
							video["duration"] = item["duration"].asInt() * 1000;
							video["url"] = "https://www.bilibili.com/video/" + item["bvid"].asString();
							video["thumbnail"] = item["cover"].asString();
							video["author"] = item["upper"]["name"].asString();
							videos.insertLast(video);
						}
					}
				}
				if (ftype == "collect") {
					return videos;
				}
				int count = Root["data"]["info"]["media_count"].asInt();
				if (pn * ps >= count) {
					break;
				}
				pn += 1;
			} else {
				return videos;
			}
		}
	}
	return videos;
}

array<dictionary> followingLive(uint page) {
	array<dictionary> videos;
	JsonReader Reader;
	JsonValue Root;
	string url = "https://api.live.bilibili.com/xlive/web-ucenter/user/following?page=" + page + "&page_size=10";
	string res = post(url);
	if (res.empty()) {
		return videos;
	}
	if (Reader.parse(res, Root) && Root.isObject()) {
		if (Root["code"].asInt() == 0) {
			JsonValue list = Root["data"]["list"];
			if (list.isArray()) {
				for (int i = 0; i < list.size(); i++) {
					JsonValue item = list[i];
					// 未开播
					if (item["live_status"].asInt() == 0) {
						return videos;
					}
					dictionary video;
					video["title"] = item["title"].asString();
					video["url"] = "https://live.bilibili.com/" + item["roomid"].asInt();
					video["thumbnail"] = item["face"].asString();
					video["author"] = item["uname"].asString();
					videos.insertLast(video);
				}
				if (page < Root["data"]["totalPage"].asUInt()) {
					array<dictionary> videos2 = followingLive(page+1);
					for (uint i = 0; i < videos2.size(); i++) {
						videos.insertLast(videos2[i]);
					}
				}
			}
		}
	}
	return videos;
}

array<dictionary> liveCategory(uint page, string cateid, string parentAreaId, uint liveRoomCount) {
	array<dictionary> videos;
	JsonReader Reader;
	JsonValue Root;
	string params = "platform=web&parent_area_id=" + parentAreaId + "&area_id=" + cateid + "&page=" + page;
	string w_rid = encWbi(params);
	string url = "https://api.live.bilibili.com/xlive/web-interface/v1/second/getList?" + params + "&w_rid=" + w_rid;
	string res = post(url);
	if (res.empty()) {
		return videos;
	}
	if (Reader.parse(res, Root) && Root.isObject()) {
		if (Root["code"].asInt() == 0) {
			JsonValue list = Root["data"]["list"];
			if (list.isArray()) {
				for (int i = 0; i < list.size(); i++) {
					JsonValue item = list[i];
					dictionary video;
					video["title"] = item["title"].asString();
					video["url"] = "https://live.bilibili.com/" + item["roomid"].asInt();
					video["thumbnail"] = item["face"].asString();
					video["author"] = item["uname"].asString();
					videos.insertLast(video);
					liveRoomCount += 1;
					if (liveRoomCount >= ConfigData.maxliveroom ) {
						return videos;
					}
				}
				if (Root["data"]["has_more"].asBool()) {
					array<dictionary> nextVideos = liveCategory(page + 1, cateid, parentAreaId, liveRoomCount);
					for (uint i = 0; i < nextVideos.size(); i++) {
						videos.insertLast(nextVideos[i]);
					}
				}
			}
		}
	}
	return videos;
}

array<dictionary> PopularHistory() {
	array<dictionary> videos;
	JsonReader Reader;
	JsonValue Root;
	string res = apiPost("/x/web-interface/popular/precious?page_size=100&page=1");
	if (res.empty()) {
		return videos;
	}
	if (Reader.parse(res, Root) && Root.isObject()) {
		if (Root["code"].asInt() != 0) {
			return videos;
		}
		JsonValue list = Root["data"]["list"];
		if (list.isArray()) {
			for (int i = 0; i < list.size(); i++) {
				JsonValue item = list[i];
				dictionary video;
				video["title"] = item["title"].asString();
				video["duration"] = item["duration"].asInt() * 1000;
				video["url"] = "https://www.bilibili.com/video/" + item["bvid"].asString();
				video["thumbnail"] = item["pic"].asString();
				video["author"] = item["owner"]["name"].asString();
				videos.insertLast(video);
			}
		}
	}
	return videos;
}

array<dictionary> PopularWeekly(string path) {
	array<dictionary> videos;
	JsonReader Reader;
	JsonValue Root;
	string num = parse(path, "num");
	if (num.empty()) {
		string res = apiPost("/x/web-interface/popular/series/list");
		if (res.empty()) {
			return videos;
		}
		if (Reader.parse(res, Root) && Root.isObject()) {
			if (Root["code"].asInt() != 0) {
				return videos;
			}
			JsonValue list = Root["data"]["list"];
			if (list.isArray()) {
				num = "" + list[0]["number"].asInt();
			}
		}
	}
	string res = apiPost("/x/web-interface/popular/series/one?number=" + num);
	if (res.empty()) {
		return videos;
	}
	if (Reader.parse(res, Root) && Root.isObject()) {
		if (Root["code"].asInt() != 0) {
			return videos;
		}
		JsonValue list = Root["data"]["list"];
		if (list.isArray()) {
			for (int i = 0; i < list.size(); i++) {
				JsonValue item = list[i];
				dictionary video;
				video["title"] = item["title"].asString();
				video["duration"] = item["duration"].asInt() * 1000;
				video["url"] = "https://www.bilibili.com/video/" + item["bvid"].asString();
				video["thumbnail"] = item["pic"].asString();
				video["author"] = item["owner"]["name"].asString();
				videos.insertLast(video);
			}
		}
	}
	return videos;
}

array<dictionary> Ranking(string path) {
	array<dictionary> videos;

	array<string> names = { "全站", "国创相关", "动画", "音乐", "舞蹈", "游戏", "知识", "科技", "运动", "汽车", "生活", "美食", "动物圈", "鬼畜", "时尚", "娱乐", "影视" };
	array<string> urls = { "www.bilibili.com/v/popular/rank/all", "www.bilibili.com/v/popular/rank/guochuang", "www.bilibili.com/v/popular/rank/douga", "www.bilibili.com/v/popular/rank/music", "www.bilibili.com/v/popular/rank/dance", "www.bilibili.com/v/popular/rank/game", "www.bilibili.com/v/popular/rank/knowledge", "www.bilibili.com/v/popular/rank/tec", "www.bilibili.com/v/popular/rank/spor", "www.bilibili.com/v/popular/rank/car", "www.bilibili.com/v/popular/rank/life", "www.bilibili.com/v/popular/rank/food", "www.bilibili.com/v/popular/rank/animal", "www.bilibili.com/v/popular/rank/kichiku", "www.bilibili.com/v/popular/rank/fashion", "www.bilibili.com/v/popular/rank/en", "www.bilibili.com/v/popular/rank/cinephile" };
	array<uint> ids = { 0, 168, 1, 3, 129, 4, 36, 188, 234, 223, 160, 211, 217, 119, 155, 5, 181 };
	int pos = -1;
	for (uint i = 0; i < urls.size(); i++) {
		if (path.find(urls[i]) >= 0) {
			pos = i;
			break;
		}
	}
	if (pos < 0) {
		return videos;
	}

	JsonReader Reader;
	JsonValue Root;

	string res = apiPost("/x/web-interface/ranking/v2?rid=" + ids[pos]);
	if (res.empty()) {
		return videos;
	}
	if (Reader.parse(res, Root) && Root.isObject()) {
		if (Root["code"].asInt() != 0) {
			return videos;
		}
		JsonValue list = Root["data"]["list"];
		if (list.isArray()) {
			for (int i = 0; i < list.size(); i++) {
				JsonValue item = list[i];
				dictionary video;
				video["title"] = item["title"].asString();
				video["duration"] = item["duration"].asInt() * 1000;
				video["url"] = "https://www.bilibili.com/video/" + item["bvid"].asString();
				video["thumbnail"] = item["pic"].asString();
				video["author"] = item["owner"]["name"].asString();
				videos.insertLast(video);
			}
		}
	}
	return videos;
}

array<dictionary> Dynamic(uint tid) {
	array<dictionary> videos;
	JsonReader Reader;
	JsonValue Root;
	string res = apiPost("/x/web-interface/dynamic/region?pn=1&ps=50&rid=" + tid);
	if (res.empty()) {
		return videos;
	}
	if (Reader.parse(res, Root) && Root.isObject()) {
		if (Root["code"].asInt() != 0) {
			return videos;
		}
		JsonValue list = Root["data"]["archives"];
		if (list.isArray()) {
			for (int i = 0; i < list.size(); i++) {
				JsonValue item = list[i];
				dictionary video;
				video["title"] = item["title"].asString();
				video["duration"] = item["duration"].asInt() * 1000;
				video["url"] = "https://www.bilibili.com/video/" + item["bvid"].asString();
				video["thumbnail"] = item["pic"].asString();
				video["author"] = item["owner"]["name"].asString();
				videos.insertLast(video);
			}
		}
	}
	return videos;
}

string md2ss(string mdid) {
	JsonReader Reader;
	JsonValue Root;
	string ssid = "";
	string res = apiPost("/pgc/review/user?media_id=" + mdid);
	if (Reader.parse(res, Root) && Root.isObject()) {
		if (Root["code"].asInt() == 0) {
			ssid = Root["result"]["media"]["season_id"].asString();
		}
	}
	return ssid;
}

// type: meida_id/season_id/ep_id
array<dictionary> Banggumi(string id, string type) {
	array<dictionary> videos;
	JsonReader Reader;
	JsonValue Root;
	if (type == "media_id") {
		id = md2ss(id);
		if (id.empty()) {
			return videos;
		}
		type = "season_id";
	}
	string url = "/pgc/view/web/season?" + type + "=" + id;
	string res = apiPost(url);
	if (res.empty()) {
		return videos;
	}
	if (Reader.parse(res, Root) && Root.isObject()) {
		if (Root["code"].asInt() != 0) {
			return videos;
		}
		JsonValue episodes = Root["result"]["episodes"];
		if (episodes.isArray()) {
			for (int i = 0; i < episodes.size(); i++) {
				JsonValue item = episodes[i];
				dictionary video;
				if (item["badge"].asString().empty()) {
					video["title"] = item["share_copy"].asString();
				} else {
					video["title"] = "【" + item["badge"].asString() + "】" + item["share_copy"].asString();
				}
				video["duration"] = item["duration"].asInt();
				video["url"] = "https://www.bilibili.com/video/" + item["bvid"].asString() + "?cid=" + item["cid"].asString();
				video["thumbnail"] = item["cover"].asString();
				videos.insertLast(video);
			}
		}
	}
	return videos;
}

array<dictionary> AudioList(string path) {
	array<dictionary> audios;
	JsonReader Reader;
	JsonValue Root;
	string id = HostRegExpParse(path, "www.bilibili.com/audio/am([0-9]+)");
	if (id.empty()) {
		return audios;
	}
	string url = "https://www.bilibili.com/audio/music-service-c/web/song/of-menu?pn=1&ps=100&sid=" + id;
	string res = post(url);
	res = HostDecompress(res);
	if (res.empty()) {
		return audios;
	}
	if (Reader.parse(res, Root) && Root.isObject()) {
		if (Root["code"].asInt() != 0) {
			return audios;
		}
		JsonValue data = Root["data"]["data"];
		if (data.isArray()) {
			for (int i = 0; i < data.size(); i++) {
				JsonValue item = data[i];
				dictionary audio;
				audio["title"] = item["title"].asString();
				audio["duration"] = item["duration"].asInt() * 1000;
				audio["url"] = "https://www.bilibili.com/audio/au" + item["statistic"]["sid"].asInt();
				audio["thumbnail"] = item["cover"].asString();
				if (item["author"].isString()) {
					audio["author"] = item["author"].asString();
				}
				audios.insertLast(audio);
			}
		}
	}
	return audios;
}

array<dictionary> Search(string path) {
	array<dictionary> videos;
	JsonReader Reader;
	JsonValue Root;
	string kw;
	if (path.find("?WithCaption") >= 0) {
		path.replace("?WithCaption", "");
		kw = HostUrlEncode(parse(path, "keyword"));
	} else {
		kw = parse(path, "keyword");
	}
	if (kw.empty()) {
		return videos;
	}
	string type = HostRegExpParse(path, "search.bilibili.com/([a-zA-Z0-9]+)");
	string url;
	if (type == "all") {
		url = "/x/web-interface/search/all/v2?keyword=" + kw;
	} else if (type == "video") {
		url = "/x/web-interface/search/type?search_type=video&keyword=" + kw;
	} else {
		return videos;
	}
	string res = apiPost(url);
	if (res.empty()) {
		return videos;
	}
	if (Reader.parse(res, Root) && Root.isObject()) {
		if (Root["code"].asInt() != 0) {
			return videos;
		}
		JsonValue list;
		if (type == "all") {
			for (int i = 0; i < Root["data"]["result"].size(); i++) {
				if (Root["data"]["result"][i]["result_type"].asString() == "video") {
					list = Root["data"]["result"][i]["data"];
					break;
				}
			}
		} else if (type == "video") {
			list = Root["data"]["result"];
		} else {
			return videos;
		}
		for (int i = 0; i < list.size(); i++) {
				JsonValue item = list[i];
				dictionary video;
				string title = item["title"].asString();
				title.replace("<em class=\"keyword\">", '');
				title.replace("</em>", '');
				video["title"] = title;
				video["content"] = title;
				video["duration"] = parseTime(item["duration"].asString());
				video["url"] = "https://www.bilibili.com/video/" + item["bvid"].asString();
				video["thumbnail"] = "https:" + item["pic"].asString();
				video["author"] = item["author"].asString();
				videos.insertLast(video);
		}
	}
	return videos;
}

array<dictionary> webDynamic(string path) {
	array<dictionary> videos;
	JsonReader Reader;
	JsonValue Root;
	string type = parse(path, "tab");
	if (type != "video") {
		type = "all";
	}
	int nums = 2;
	string offset;
	string baseurl ="/x/polymer/web-dynamic/v1/feed/all?timezone_offset=-480&type=" + type;
	for (int i = 1; i <= nums; i++) {
		string url = baseurl + "&page=" + i;
		if (!offset.empty()) {
			url += "&offset=" + offset;
		}
		string res = apiPost(url);
		if (res.empty()) {
			return videos;
		}
		if (Reader.parse(res, Root) && Root.isObject()) {
			if (Root["code"].asInt() != 0) {
				return videos;
			}
			JsonValue list = Root["data"]["items"];
			if (list.isArray()) {
				offset = Root["data"]["offset"].asString();
				for (int j = 0; j < list.size(); j++) {
					JsonValue dynamic = list[j]["modules"]["module_dynamic"];
					if (dynamic.isObject()) {
						JsonValue major = dynamic["major"];
						if (!major.isObject()) {
							continue;
						}
						string author = list[j]["modules"]["module_author"]["name"].asString();
						JsonValue archive = major["archive"];
						if (archive.isObject()) {
							if (archive["bvid"].isString() && !archive["bvid"].asString().empty()) {
								string bvid = archive["bvid"].asString();
								dictionary video;
								video["title"] = "视频 | " + archive["title"].asString();
								video["duration"] = parseTime(archive["duration_text"].asString());
								video["url"] = "https://www.bilibili.com/video/" + bvid;
								video["thumbnail"] = archive["cover"].asString();
								video["author"] = author;
								videos.insertLast(video);
							}
							continue;
						}
						JsonValue live_rcmd = major["live_rcmd"];
						if (live_rcmd.isObject()) {
							string content_str = live_rcmd["content"].asString();
							JsonValue content;
							if (Reader.parse(content_str, content) && content.isObject()) {
								if (content["live_play_info"]["live_status"].asInt() == 1) {
									dictionary live;
									live["title"] = "直播 | " + content["live_play_info"]["title"].asString();
									live["url"] = "https://live.bilibili.com/" + content["live_play_info"]["room_id"].asString();
									live["thumbnail"] = content["live_play_info"]["cover"].asString();
									live["author"] = author;
									videos.insertLast(live);
								}
							}
							continue;
						}
					}
				}
				if (!Root["data"]["has_more"].asBool()) {
					break;
				}
			}
		}
	}
	return videos;
}

array<dictionary> Recommend(uint page) {
	array<dictionary> videos;
	JsonReader Reader;
	JsonValue Root;
	const uint nums = 5;
	string url ="/x/web-interface/index/top/feed/rcmd?y_num=3&fresh_type=4&feed_version=V8&fresh_idx_1h="+page+"&fetch_row="+(3*page+1)+"&fresh_idx="+page+"&brush="+page+"&homepage_ver=1&ps=12&last_y_num=4&outside_trigger=";
	string res = apiPost(url);
	if (res.empty()) {
		return videos;
	}
	if (Reader.parse(res, Root) && Root.isObject()) {
		if (Root["code"].asInt() != 0) {
			return videos;
		}
		JsonValue list = Root["data"]["item"];
		if (list.isArray()) {
			for (int i = 0; i < list.size(); i++) {
				JsonValue item = list[i];
				if (item["bvid"].asString().empty()) {
					continue;
				}
				dictionary video;
				video["thumbnail"] = item["pic"].asString();
				video["author"] = item["owner"]["name"].asString();
				if (item["uri"].asString().find("live.bilibili.com") >= 0) {
					video["title"] = "直播 | " + item["title"].asString();
					video["url"] = item["uri"].asString();
				} else {
					video["title"] = item["title"].asString();
					video["duration"] = item["duration"].asInt() * 1000;
					video["url"] = item["uri"].asString();
				}
				videos.insertLast(video);
			}
		}
	}
	if (page < nums) {
		array<dictionary> videos2 = Recommend(page+1);
		for (uint i = 0; i < videos2.size(); i++) {
			videos.insertLast(videos2[i]);
		}
	}
	return videos;
}

int getItag(int qn) {
	array<int> qns = {10000, 400, 250, 150, 80};
	int idx = qns.find(qn);
	if (idx >= 0) {
		return idx;
	}
	return qn;
}

int getTrueItag(int itag) {
	array<int> itags = {1282,1283,1272,1273,1262,1263,1207,1212,1213,1167,1172,1173,1127,1132,1133,807,812,813,647,652,653,327,332,333,167,172,173,67,72,73};
	array<int> tis = {102,571,101,702,266,701,138,272,401,299,303,699,264,271,400,137,248,399,136,247,398,135,244,397,134,243,396,133,242,395};
	int idx = itags.find(itag);
	if (idx >= 0) {
		return tis[idx];
	}
	return itag;
}

int getAudioItag(int id) {
	array<int> ids = {30280, 30232, 30216};
	array<int> itags = {327, 256, 139};
	int idx = ids.find(id);
	if (idx >= 0) {
		return itags[idx];
	}
	return id;
}

string getVideoquality(int qn) {
	array<int> qns = {127, 126, 125, 120, 116, 112, 80, 74, 64, 32, 16, 6};
	array<string> qualities = {"8K 超高清", "杜比视界", "HDR 真彩色", "4K 超清", "1080P60 高帧率", "1080P+ 高码率", "1080P 高清", "720P60 高帧率", "720P 高清", "480P 清晰", "360P 流畅", "240P 极速"};
	int idx = qns.find(qn);
	if (idx >= 0) {
		return qualities[idx];
	}
	return "未知";
}

string getCodec(int codecid) {
	array<int> codecids = {7, 12, 13};
	array<string> codec = {" AVC", " HEVC", " AV1"};
	int idx = codecids.find(codecid);
	if (idx >= 0) {
		return codec[idx];
	}
	return "未知";
}

string Audio(const string &in path, dictionary &MetaData, array<dictionary> &QualityList) {
	string id = HostRegExpParse(path, "/audio/au([0-9]+)");
	JsonReader Reader;
	JsonValue Root;
	string url;
	string res;

	res = post("https://www.bilibili.com/audio/music-service-c/web/song/info?sid=" + id);
	res = HostDecompress(res);
	if (Reader.parse(res, Root) && Root.isObject()) {
		if (Root["code"].asInt() != 0) {
			return "";
		}
		JsonValue data = Root["data"];
		MetaData["title"] = data["title"].asString();
		MetaData["thumbnail"] = data["cover"].asString();
		if (data["author"].isString()) {
			MetaData["author"] = data["author"].asString();
		}
	}

	status = 3;
	res = post("https://www.bilibili.com/audio/music-service-c/web/url?privilege=2&quality=2&sid=" + id);
	res = HostDecompress(res);
	if (Reader.parse(res, Root) && Root.isObject()) {
		if (Root["code"].asInt() != 0) {
			return "";
		}
		JsonValue data = Root["data"]["cdns"];
		if (data.isArray()) {
			return data[0].asString();
		}
	}
	return url;
}

string makeLiveV2PlayUrl(int room_id, int qn) {
	return "https://api.live.bilibili.com/xlive/web-room/v2/index/getRoomPlayInfo?room_id=" + room_id + "&qn=" + qn + "&protocol=0,1&format=0,2&codec=0,1";
}

array<JsonValue> getLiveV2Codecs(JsonValue root, bool hls) {
	array<JsonValue> result;
	if (!root.isObject() || root["code"].asInt() != 0) {
		return result;
	}
	JsonValue streams = root["data"]["playurl_info"]["playurl"]["stream"];
	for (int i = 0; streams.isArray() && i < streams.size(); i++) {
		if (streams[i]["protocol_name"].asString() != (hls ? "http_hls" : "http_stream")) {
			continue;
		}
		JsonValue formats = streams[i]["format"];
		for (int j = 0; formats.isArray() && j < formats.size(); j++) {
			if (formats[j]["format_name"].asString() != (hls ? "fmp4" : "flv")) {
				continue;
			}
			JsonValue codecs = formats[j]["codec"];
			for (int k = 0; codecs.isArray() && k < codecs.size(); k++) {
				string name = codecs[k]["codec_name"].asString();
				if (name == "avc" || name == "hevc") {
					result.insertLast(codecs[k]);
				}
			}
		}
	}
	return result;
}

// 默认使用实际返回的最高档，同档优先 HEVC；指定档位时拒绝接口降档。
array<string> getLiveV2StreamUrls(const array<JsonValue> &in codecs, int requestedQn) {
	array<string> selected;
	int selectedQn = 0;
	bool selectedHevc = false;
	for (uint i = 0; i < codecs.size(); i++) {
		JsonValue codec = codecs[i];
		int qn = codec["current_qn"].asInt();
		bool hevc = codec["codec_name"].asString() == "hevc";
		if (qn <= 0 || (requestedQn > 0 && qn != requestedQn) || qn < selectedQn) {
			continue;
		}
		if (qn == selectedQn && (selectedHevc || !hevc)) {
			continue;
		}
		string baseUrl = codec["base_url"].asString();
		if (baseUrl.empty()) {
			continue;
		}
		array<string> urls;
		JsonValue urlInfo = codec["url_info"];
		for (int j = 0; urlInfo.isArray() && j < urlInfo.size() && urls.size() < 2; j++) {
			string host = urlInfo[j]["host"].asString();
			if (!host.empty()) {
				string url = host + baseUrl + urlInfo[j]["extra"].asString();
				if (urls.find(url) < 0) {
					urls.insertLast(url);
				}
			}
		}
		if (!urls.empty()) {
			selected = urls;
			selectedQn = qn;
			selectedHevc = hevc;
		}
	}
	return selected;
}

array<string> getLiveV2Urls(JsonValue root, int qn, array<JsonValue> &out codecs) {
	codecs = getLiveV2Codecs(root, false);
	array<string> urls = getLiveV2StreamUrls(codecs, qn);
	if (urls.empty()) {
		codecs = getLiveV2Codecs(root, true);
		urls = getLiveV2StreamUrls(codecs, qn);
	}
	return urls;
}

void setBilibiliPlaybackHeaders(const string &in url) {
	HostSetUrlRefererHTTP(url, "https://www.bilibili.com");
	HostSetUrlUserAgentHTTP(url, BILIBILI_USER_AGENT);
}

array<int> getLiveV2AcceptQn(const array<JsonValue> &in codecs) {
	array<int> qns;
	for (uint i = 0; i < codecs.size(); i++) {
		JsonValue codec = codecs[i];
		int currentQn = codec["current_qn"].asInt();
		if (currentQn > 0 && qns.find(currentQn) < 0) {
			qns.insertLast(currentQn);
		}
		JsonValue accepted = codec["accept_qn"];
		for (int j = 0; accepted.isArray() && j < accepted.size(); j++) {
			int qn = accepted[j].asInt();
			if (qn > 0 && qns.find(qn) < 0) {
				qns.insertLast(qn);
			}
		}
	}
	qns.sortDesc();
	return qns;
}

string getLiveV2QualityDesc(JsonValue qualities, int qn) {
	string shortDesc;
	for (int i = 0; qualities.isArray() && i < qualities.size(); i++) {
		if (qualities[i]["qn"].asInt() != qn || qualities[i]["eotf"].asInt() > 0) {
			continue;
		}
		JsonValue detail = qualities[i]["media_base_desc"]["detail_desc"];
		string desc = detail["desc"].asString();
		if (!desc.empty()) {
			JsonValue tags = detail["tag"];
			array<string> labels;
			for (int j = 0; tags.isArray() && j < tags.size(); j++) {
				string tag = tags[j].asString();
				if (!tag.empty() && labels.find(tag) < 0) {
					desc += (labels.empty() ? "（" : "、") + tag;
					labels.insertLast(tag);
				}
			}
			if (!labels.empty()) {
				desc += "）";
			}
			return desc;
		}
		if (shortDesc.empty()) {
			shortDesc = qualities[i]["desc"].asString();
		}
	}
	return shortDesc.empty() ? "清晰度 " + qn : shortDesc;
}

// 兜底方案：API 取不到直播流时，直接抓取直播页 HTML，
// 从全局变量 window.__NEPTUNE_IS_MY_WAIFU__ 中解析出 roomInitRes 数据。
// 该全局变量的 roomInitRes 节点结构与 v2 接口返回的 root 完全一致
// @return 解析成功返回对齐 API 的正常回包，失败返回空字符串
JsonValue getRoomInitResFromHtml(string roomPath) {
    JsonValue root;
    JsonValue roomInitRes;
	// 抓取直播页 HTML（复用 post，自带 UA / Referer / Cookie）
	string html = post(roomPath);
	if (html.empty()) {
		log("fallback: 直播页 HTML 为空");
		return roomInitRes;
	}

	// 截取 window.__NEPTUNE_IS_MY_WAIFU__ = {...} 中的 JSON 文本。
	// 该赋值后紧跟另一段脚本，需要从变量名之后开始做大括号配平来定位 JSON 边界。
	int anchor = html.find("window.__NEPTUNE_IS_MY_WAIFU__");
	if (anchor < 0) {
		log("fallback: 未找到 __NEPTUNE_IS_MY_WAIFU__ 全局变量");
		return roomInitRes;
	}

	// 从锚点之后找到第一个 '{' 作为 JSON 起点
	int start = html.find("{", anchor);
	if (start < 0) {
		log("fallback: 未找到 JSON 起始花括号");
		return roomInitRes;
	}

	// 大括号配平，找到与起点匹配的 '}'，得到完整 JSON 子串。
	// 需感知字符串字面量与转义，避免标题、简介等字段中的花括号破坏配平。
	int depth = 0;
	int end = -1;
	bool inString = false;
	bool escaped = false;
	for (int i = start; i < int(html.length()); i++) {
		string ch = html.substr(i, 1);
		if (inString) {
			// 字符串内部：处理转义，遇到未转义的引号则结束字符串
			if (escaped) {
				escaped = false;
			} else if (ch == "\\") {
				escaped = true;
			} else if (ch == "\"") {
				inString = false;
			}
			continue;
		}
		if (ch == "\"") {
			inString = true;
		} else if (ch == "{") {
			depth += 1;
		} else if (ch == "}") {
			depth -= 1;
			if (depth == 0) {
				end = i;
				break;
			}
		}
	}
	if (end < 0) {
		log("fallback: JSON 花括号未配平");
		return roomInitRes;
	}

	string jsonText = html.substr(start, end - start + 1);

	JsonReader reader;
	if (!(reader.parse(jsonText, root) && root.isObject())) {
		log("fallback: 全局变量 JSON 解析失败");
		return root;
	}

	// roomInitRes 节点等价于 v2 接口的 root，直接复用既有解析逻辑
    roomInitRes = root["roomInitRes"];
	if (!roomInitRes.isObject()) {
		log("fallback: 未找到 roomInitRes 节点");
		return roomInitRes;
	}

	return roomInitRes;
}

void startLiveDanmaku(int room_id, const string &in title) {
	string helper = bilibiliSubtitleHelper();
	if (!HostFileExist(helper)) {
		log("找不到直播弹幕辅助程序");
		return;
	}
	string args = "-spawn -room=" + room_id +
		" -title=" + HostUrlEncode(title) + danmakuStyleArgs();
	HostExecuteProgram(helper, args);
}

string Live(string id, const string &in path, dictionary &MetaData, array<dictionary> &QualityList) {
	string url = "";
	string liveTitle;
	int room_id = parseInt(id);
	string res = post("https://api.live.bilibili.com/xlive/web-room/v1/index/getInfoByRoom?room_id=" + id);
	JsonReader Reader;
	JsonValue Root;
	// 房间资料请求失败不代表直播不可播放，播放接口也接受短号。
	if (Reader.parse(res, Root) && Root.isObject() && Root["code"].asInt() == 0) {
		JsonValue data = Root["data"]["room_info"];
		string author = Root["data"]["anchor_info"]["base_info"]["uname"].asString();
		liveTitle = data["title"].asString();
		MetaData["title"] = liveTitle;

		string desc = data["description"].asString();
		if (desc.empty()) {
			desc = data["title"].asString();
		}
		MetaData["author"] = author;
		MetaData["content"] = data["area_name"].asString() + " | " + desc;
		MetaData["webUrl"] = makeWebUrl(path);
		MetaData["thumbnail"] = data["cover"].asString();
		if (data["room_id"].asInt() > 0) {
			room_id = data["room_id"].asInt();
		}
	}
	log("room_id: " + room_id);
	status = 3;
	// PotPlayer may reselect its preferred quality when reopening the stream.
	int requestedQn = parseInt(HostRegExpParse(path, "[?&]qn=([1-9][0-9]{0,5})(?:&|#|$)"));
	res = post(makeLiveV2PlayUrl(room_id, requestedQn > 0 ? requestedQn : 30000));
	JsonValue playRoot;
	if (Reader.parse(res, playRoot) && playRoot.isObject() && playRoot["code"].asInt() == 0) {
		int resolvedRoom = playRoot["data"]["room_id"].asInt();
		if (resolvedRoom > 0) {
			room_id = resolvedRoom;
		}
	}
	array<JsonValue> codecs;
	array<string> defaultUrls = getLiveV2Urls(playRoot, requestedQn, codecs);
	bool fallback = defaultUrls.empty();
	if (fallback) {
		log("live api data is not ready, try get from html");
		string roomPath = "https://live.bilibili.com/" + (room_id > 0 ? "" + room_id : id);
		playRoot = getRoomInitResFromHtml(roomPath);
		defaultUrls = getLiveV2Urls(playRoot, requestedQn, codecs);
		if (!defaultUrls.empty() && playRoot["data"]["room_id"].asInt() > 0) {
			room_id = playRoot["data"]["room_id"].asInt();
		}
	}

	if (!defaultUrls.empty()) {
		url = defaultUrls[0];
		for (uint i = 0; i < defaultUrls.size(); i++) {
			setBilibiliPlaybackHeaders(defaultUrls[i]);
		}
		if (@QualityList !is null && requestedQn == 0) {
			JsonValue qualities = playRoot["data"]["playurl_info"]["playurl"]["g_qn_desc"];
			array<int> qns = getLiveV2AcceptQn(codecs);
			for (uint i = 0; i < qns.size(); i++) {
				int qn = qns[i];
				array<string> urls = getLiveV2StreamUrls(codecs, qn);
				if (urls.empty() && !fallback) {
					JsonValue qualityRoot;
					if (Reader.parse(post(makeLiveV2PlayUrl(room_id, qn)), qualityRoot)) {
						array<JsonValue> qualityCodecs;
						urls = getLiveV2Urls(qualityRoot, qn, qualityCodecs);
					}
				}
				if (urls.empty()) {
					continue;
				}
				string desc = getLiveV2QualityDesc(qualities, qn);
				for (uint j = 0; j < urls.size(); j++) {
					string label = playbackLineLabel(desc, j != 0);
					dictionary item;
					item["url"] = urls[j];
					item["quality"] = label;
					item["qualityDetail"] = label;
					item["itag"] = getItag(qn) + (j == 0 ? 0 : 20);
					setBilibiliPlaybackHeaders(urls[j]);
					QualityList.insertLast(item);
				}
			}
		}
		if (ConfigData.danmakuEnable && @MetaData !is null) {
			if (liveTitle.Trim().empty()) {
				liveTitle = "Bilibili 直播 " + id;
				MetaData["title"] = liveTitle;
			}
			startLiveDanmaku(room_id, liveTitle.Trim());
		}
	} else if (requestedQn > 0 && @MetaData !is null) {
		MetaData["errorMessage"] = "Bilibili 未返回指定清晰度（qn=" + requestedQn + "）的直播流。";
	}

	return url;
}

bool PlayitemCheck(const string &in path) {
	status = 0;
	if (path.find("bilibili.com") < 0) {
		return false;
	}

	if (path.find("/video/BV") >= 0) {
		return true;
	}

	if (path.find("live.bilibili.com") >= 0) {
		return true;
	}
	if (path.find("www.bilibili.com/audio/au") >= 0) {
		return true;
	}

	return false;
}

bool PlaylistCheck(const string &in path) {
	status = 0;
	if (path.find("bilibili.com") < 0) {
		return false;
	}
	if (!parseBVId(path).empty()) {
		// Let PlayitemParse honor a specific part rather than opening the full list at P1.
		return parse(path, "cid").empty() && parseInt(parse(path, "p", "1")) <= 1;
	}
	if (!parseAVId(path).empty()) {
		return true;
	}
	if (path.find("search.bilibili.com") >= 0) {
		return true;
	}
	if (path.find("/watchlater") >= 0) {
		return true;
	}
	if (path.find("/account/history") >= 0) {
		return true;
	}
	if (path.find("space.bilibili.com") >= 0) {
		if (path.find("/video") >= 0) {
			return true;
		}
		else if (path.find("/audio") >= 0) {
			return true;
		}
		else if (path.find("/favlist") >= 0) {
			return true;
		}
		else if (path.find("lists") >= 0) {
			return true;
		}
		else if (HostRegExpParse(path, "/([0-9]+)/[a-zA-Z0-9]").empty()) {
			return true;
		}
		else {
			return false;
		}
	}
	if (path.find("/medialist/detail/ml") >= 0) {
		return true;
	}
	if (path.find("link.bilibili.com") >= 0 && path.find("/user-center/follow") >= 0) {
		return true;
	}
	if(path.find("live.bilibili.com") >= 0){
		return true;
	}
	if (path.find("www.bilibili.com") >= 0 && HostRegExpParse(path, "www.bilibili.com/([a-zA-Z0-9]+)").empty()) {
		return true;
	}
	if (path.find("bangumi/media/md") >= 0) {
		return true;
	}
	if (path.find("bangumi/play/") >= 0) {
		return true;
	}
	if (path.find("www.bilibili.com/v/popular/rank") >= 0) {
		return true;
	}
	if (path.find("www.bilibili.com/v/popular/history") >= 0) {
		return true;
	}
	if (path.find("www.bilibili.com/v/popular/weekly") >= 0) {
		return true;
	}
	if (gettid(path) > 0) {
		return true;
	}
	if (path.find("www.bilibili.com/audio/am") >= 0) {
		return true;
	}
	if (path.find("t.bilibili.com") >= 0) {
		return true;
	}

	return false;
}

array<dictionary> PlaylistParse(const string &in path) {
	log("Playlist path", path);
	status = 1;
	array<dictionary> result;

	string bvid = parseBVId(path);
	if (!bvid.empty()) {
		return VideoPages(bvid);
	}
	string avid = parseAVId(path);
	if (!avid.empty()) {
		return VideoPages(avid);
	}
	if (path.find("/watchlater") >= 0) {
		return watchlater();
	}
	if (path.find("/account/history") >= 0) {
		return History();
	}
	if (path.find("search.bilibili.com") >= 0) {
		return Search(path);
	}
	if (path.find("space.bilibili.com") >= 0) {
		if (path.find("/video") >= 0) {
			return spaceVideo(path);
		}
		else if (path.find("/audio") >= 0) {
			return spaceAudio(path);
		}
		else if (path.find("/favlist") >= 0) {
			return FavList(path);
		}
		else if (path.find("lists") >= 0) {
			return Channel(path);
		}
		else if (HostRegExpParse(path, "/([0-9]+)/[a-zA-Z0-9]").empty()) {
			return spaceVideo(path);
		}
	}
	if (path.find("/medialist/detail/ml") >= 0) {
		return FavList(path);
	}
	if (path.find("link.bilibili.com") >= 0 && path.find("/user-center/follow") >= 0) {
		return followingLive(1);
	}
	if(path.find("live.bilibili.com") >= 0) {
		if(path.find("areaId") >= 0){
			return liveCategory(1,HostRegExpParse(path, "areaId=([0-9]+)"), HostRegExpParse(path, "parentAreaId=([0-9]+)"), 0);
		}
		if(path.find("lol") >= 0){
			return liveCategory(1,"86","2", 0);
		}
		if(path.find("hpjy") >= 0){
			return liveCategory(1,"256","3", 0);
		}
	}
	if (path.find("www.bilibili.com") >= 0 && HostRegExpParse(path, "www.bilibili.com/([a-zA-Z0-9]+)").empty()) {
		return Recommend(1);
	}
	if (path.find("bangumi/media/md") >= 0) {
		return Banggumi(HostRegExpParse(path, "bangumi/media/md([0-9]+)"), "media_id");
	}
	if (path.find("bangumi/play/ep") >= 0) {
		return Banggumi(HostRegExpParse(path, "bangumi/play/ep([0-9]+)"), "ep_id");
	}
	if (path.find("bangumi/play/ss") >= 0) {
		return Banggumi(HostRegExpParse(path, "bangumi/play/ss([0-9]+)"), "season_id");
	}
	if (path.find("www.bilibili.com/v/popular/rank") >= 0) {
		return Ranking(path);
	}
	if (path.find("www.bilibili.com/v/popular/history") >= 0) {
		return PopularHistory();
	}
	if (path.find("www.bilibili.com/v/popular/weekly") >= 0) {
		return PopularWeekly(path);
	}
	if (path.find("www.bilibili.com/audio/am") >= 0) {
		return AudioList(path);
	}
	uint tid = gettid(path);
	if (tid > 0) {
		return Dynamic(tid);
	}
	if (path.find("t.bilibili.com") >= 0) {
		return webDynamic(path);
	}

	return result;
}

string PlayitemParse(const string &in path, dictionary &MetaData, array<dictionary> &QualityList) {
	log("Playitem path", path);
	status = 2;
	if (path.find("/video/BV") >= 0) {
		string bvid = parseBVId(path);
		return Video(bvid, path, MetaData, QualityList);
	}
	if (path.find("live.bilibili.com") >= 0) {
		string id = HostRegExpParse(path, "live.bilibili.com/([0-9]+)");
		if (!id.empty()) {
			return Live(id, path, MetaData, QualityList);
		}
	}
	if (path.find("www.bilibili.com/audio/au") >= 0) {
		return Audio(path, MetaData, QualityList);
	}

	return path;
}
