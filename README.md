# BridgeChat iOS �û��ͻ���

ԭ�� SwiftUI ���̣�Ŀ�� iOS 15 ����ߣ�Bundle ID Ϊ `app.bridgechat.ios`���汾 `0.2.4`��Build `6`���û��ӿڹ̶�Ϊ `http://203.91.74.14:9979`�����ṩ��ַ��д���л���ڡ�ֻ�ṩ�û�ע�ᡢ��¼��������һ����Ự���������죻û�к�̨�������棬Ҳ��Ҫ���ֻ������� Telegram �ֻ��š���֤���������֤���롣

�˹����ṩ���ֹ�����ڣ�GitHub Actions / Mac ������**δǩ����� IPA**���Լ���������֤��󵼳���ǩ�� IPA��δǩ��������Ҫ��ʹ���Լ���֤�鼰ƥ��������ļ�ǩ������ܰ�װ�������ɹ������ Actions ��ʵ�����кͲ���У����Ϊ׼������������谲װ�����ա�

2026-12-09 �״��ƶ˹�����ͨ����Xcode 16.4��iPhoneOS SDK 18.5��Release/arm64���汾 `0.2.0` / Build `2`�����ز������� Windows �ٴ�ͨ�����ṹ����ִ��Ȩ�ޡ�Mach-O ����ܹ��� SHA-256 У�顣[�״γɹ�������¼](https://github.com/duanyiba/Sharegram/actions/runs/48322574530)���ⲻ����ǩ������װ��������ܲ����Ѿ���ɡ�

## GitHub Actions ����δǩ�� IPA

�ֿ��Ŀ¼�� `.github/workflows/ios-unsigned.yml` ʹ�� GitHub macOS 15 ����������������ƻ��֤�顢����� Secrets��

1. ���͹��̵� `main`������ Actions �� **Build unsigned iOS IPA** ��ѡ�� **Run workflow**��
2. �ȴ�����ɹ���������ҳ������ `BridgeChat-iOS-unsigned-�������-���Դ���` artifact���״ι���������û�г��Դ�����׺����
3. ��ѹ artifact����� `BridgeChat-0.2.4-unsigned.ipa`��SHA-256 �ļ���IPA У�鱨��� Xcode �汾��¼��
4. ʹ���Լ���ǩ�����߶� IPA ǩ����������ƥ�� Bundle ID �������ļ���Ȼ��װ��

`build-unsigned.sh` ʹ�� Release��iPhoneOS SDK��`arm64` �ܹ� Archive���ڹرմ���ǩ������ʵ `.app` ����� `Payload/BridgeChat.app`��`verify-unsigned-ipa.py` ���ƽ̨��Mach-O ��ִ���ļ���Ȩ�޺Ͱ汾�������󽻸�ģ��������Դ��ѹ������δǩ�� IPA ����ֱ���ϴ���Ҫ��ǩ���ķ�������װ������ڣ�ǩ����ɺ��ٷ�����

Mac ����ִ��ͬһ���̣�

```sh
bash build-unsigned.sh
```

���λ�� `build/unsigned.����ַ�/artifacts/`��ÿ��ʹ�ö���Ŀ¼��Windows ������ `python verify-unsigned-ipa.py �ļ�.ipa` �������ز������ִ�� Xcode ������

## �򿪲�����

1. �ڰ�װ�� Xcode �� Mac �ϴ� `BridgeChat.xcodeproj`��ѡ���� Scheme `BridgeChat`��
2. �������Լ��� Apple Developer Team��ǩ��֤�鼰ƥ�� `app.bridgechat.ios` �������ļ����ֿⲻ�����κ�֤��˽Կ�������ļ���
3. ������ģ���������飬��ִ�У�

```sh
xcodebuild -project BridgeChat.xcodeproj -scheme BridgeChat \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

4. ���к�ֱ��ע�᱾ϵͳ�˺Ų���¼���ٶһ�����Ա���ɵļ����롣�ͻ����������õ�ַ�����ɹ�������� Telegram �˺ź�ʼ����ʱ����û�п����˺�ʱӦ����������ȴ�����Ա������

�������ָ�������ַ�� `203.91.74.14` ���� HTTP �������⣬API ��ֻ���̶ܹ�Э�顢�����Ͷ˿ڲ��ܾ��ض���HTTP �����ܵ�¼ƾ�ݺ���Ϣ�������л� HTTPS ʱ���޸�ͳһ��ַ���ò����¹��������ܽ��ڿͻ����ⲿ���ĵ�ַ��

## ֤��ǩ���ַ�

����Ŀ��֤��ǩ���ַ�׼����û�� App Store ��ת��ڡ�

- **Ad Hoc / Release Testing**��ʹ���������Ŷӵ���Ч����֤��Ͷ�Ӧ�����ļ���Ŀ���豸��Ǽǲ������������ļ��С�
- **��ҵ�ڲ��ַ�**��������ȷ�����õ� Apple Developer Enterprise Program Ȩ��ʱ��ʹ�ö�Ӧ��ҵ����֤�鼰�����ļ�����������������֯�ڲ�ʹ�÷�Χ��
- iOS ��װʱ�Ի���֤ǩ�����豸�ʸ������ļ���Ч�ڡ�֤��������ļ�ʧЧ����Ҫ���ºϷ�ǩ���ͷ������˹���û���ƹ�ǩ����֤���߼���

���� Xcode �� Archive���ٴ� Organizer ������Ҳ��ʹ�����ṩ�Ľű���

```sh
export BRIDGECHAT_TEAM_ID='YOUR_TEAM_ID'
export BRIDGECHAT_PROFILE_NAME='YOUR_PROFILE_NAME'
export BRIDGECHAT_SIGNING_IDENTITY='Apple Distribution'
export BRIDGECHAT_EXPORT_METHOD='release-testing'
bash macbuild.sh
```

�ű����ȼ�鱾�� `xcodebuild -help` �Ƿ�֧����ѡ������ʽ��Ȼ��ʹ���ֶ�ǩ�� Archive �������� `build/export`���ɰ� Xcode ��ֻ֧�־����ƣ�����ȷ���� `BRIDGECHAT_EXPORT_METHOD=ad-hoc`�����кϷ���ҵ�ַ��ʸ�ʱ����Ϊ `enterprise`���Ե�ǰ��װ�� Xcode ��ʵ�������ļ�֧�ֵķ�ʽΪ׼��`ExportOptions.plist.example` �ǲ���˽�����ϵ�����ʾ����

��Ҫ�� `.p12`��˽Կ����� `.mobileprovision` �ύ�����̡�����ʱ��Ҫ֤�鼰��˽Կ���� Mac Կ�״��С���Ӧ�����ļ��Ѱ�װ��Ҫʹ�������¸���ԭ App��Ӧ����ƥ��� Bundle ID��ǩ�������������ļ��������� Build��

## �������

��ǰ HTTP ����֧�� iOS �� HTTPS ��װ�嵥���̣��˺�ҳ��˵���ݲ�֧��Ӧ���ڰ�װ���£��� IPA ������ǩ����װ��δ���л� HTTPS ���ʹ��ͬԴ HTTPS ��װ��ڣ��� Safari/iOS ��֤֤�鲢ȷ�ϰ�װ��App ���ᾲĬ�滻������

IPA ����ͺ�̨������������Ŀ���������ߴ������� iOS ���̲���ѹ���Ա��Կ�������������Կ���� App��

## �Ự����Ч��

- �������Ʊ����� `WhenUnlockedThisDeviceOnly` Կ�״���û��������롢�����롢�������Ĳ���־�д�� UserDefaults ������������ݿ⡣���ٶ�ȡ�򱣴� UserDefaults �ķ�������ַ��������ֻ�ڱ���ķ����ַ�����õ�ַһ��ʱ�ָ����������������µ�¼��
- API ����ʹ����ʱ URLSession���޴��̻��棬�ܾ��ض��򣬲���� Bearer ���Ƹ�����ת���͵�������Դ��
- ������Ч��ʹ�÷��������ص� `server_time` �� `expires_at` ���㵥��ʱ�ӽ�ֹʱ�䣬ǰ̨��ʱ�˳�������ǰ̨Ҳ���ٴμ�顣���ڼ����������� 401 ʱ���Կ�״����ơ���Ϣ�б��͵�ǰ�Ự��
- �����̨ʱ���չʾ���ݲ���ʾ���֣����½���ǰ̨��������֤�����״̬�����������󲻻ָ���ʷ�������ģ�������ȷ����Ȩ������¼��ء�
- ǰ̨Լÿ 3 ����ѯ����ʷ���� 50�C200 ����ÿ���滻�������ڣ���ӳ�༭��ɾ��������ʵ��������Ϣ�ӿ��е��յ���Ϣ�ύ�Ѷ���δ֪ý��Ͷ�ʱ��Ϣ���÷�����ռλ��ʾ��
- ͬһ���ͳ��Ե����Ը��� UUID�����ⳬʱ����ֱ�ӵ����ظ���Ϣ��`pending` ��ʾ���ڷ��ͣ�`sent` �������Է��Ѷ���

## Mac / ��������嵥

Release ����ܹ� Archive ��δǩ�� IPA �ṹ�����ͨ�����������������δ��ɣ�

1. ����ʵ��֤���������ļ����ǩ���������õ������װ������ģ����������δִ�С�
2. ��֤ע�ᡢ�������롢�޿����˺š�����ɹ���ͬһ���������ظ��һ���
3. ����Աͣ���û����������ȷ�� App �յ� 401 �����˽�ܽ��档
4. ʹ�ö�ʱ�����Լ����룬��֤ǰ̨����̨�󷵻ء�������������ĵ�����Ϊ��
5. ���͡����ա����ԡ����ظ��ࡢɾ����Ϣ�������Ѷ������ǰ��̨�л���й¶�����ͼ��
6. �ԺϷ��Ǽ��豸��װǩ�� IPA���ٷ������� Build����֤ͬԴ HTTPS ��װҳ��ϵͳ��װ��ʾ��

�ٷ����ϣ�[Xcode �ַ�����](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases)��[Archive �����ļ�](https://help.apple.com/xcode/mac/current/en.lproj/deva1f2ab5a2.html)��[�����й����뵼��](https://developer.apple.com/library/archive/technotes/tn2339/_index.html)��[Keychain Services](https://developer.apple.com/documentation/security/keychain-services)��
